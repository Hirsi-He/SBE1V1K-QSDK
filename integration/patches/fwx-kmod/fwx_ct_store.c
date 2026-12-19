// SPDX-License-Identifier: GPL-2.0
/*
 * fwx_ct_store.c - 每连接状态存储（替代内核补丁里的 struct nf_conn::fwx_data）
 *
 * 设计要点：
 *  - 固定大小哈希表，初始化时一次分配，包处理路径上不再 kmalloc；
 *  - 键 = (nf_conn 指针, 五元组哈希)。nf_conn 指针只做身份标识，从不解引用，
 *    连接释放后条目靠 TTL 老化复用；五元组哈希避免指针复用时串状态；
 *  - 每个桶独立 spinlock（软中断上下文），临界区只做结构体拷贝。
 */
#include <linux/slab.h>
#include <linux/jhash.h>
#include <linux/jiffies.h>
#include <linux/spinlock.h>
#include <linux/string.h>
#include <linux/in6.h>
#include <net/netfilter/nf_conntrack.h>

#include "fwx_ct_store.h"

#define FWX_CT_BUCKETS		256
#define FWX_CT_PER_BUCKET	16
#define FWX_CT_TTL		(600 * HZ)

struct fwx_ct_entry {
	struct hlist_node	node;
	const struct nf_conn	*ct;
	u32			tuple_hash;
	unsigned long		stamp;
	struct fwx_ct_state	st;
};

struct fwx_ct_bucket {
	spinlock_t		lock;
	struct hlist_head	head;
};

static struct fwx_ct_entry *fwx_entries;
static struct fwx_ct_bucket fwx_buckets[FWX_CT_BUCKETS];

static u32 fwx_tuple_hash(const flow_info_t *flow)
{
	u32 a = flow->src;
	u32 b = flow->dst;
	u32 ports = ((u32)flow->sport << 16) | flow->dport;

	if (flow->src6 && flow->dst6)
		return jhash_3words(jhash(flow->src6, sizeof(*flow->src6), 0),
				    jhash(flow->dst6, sizeof(*flow->dst6), 0),
				    jhash_1word(ports, (u32)flow->l4_protocol), 0);

	return jhash_3words(a, b, ports, (u32)flow->l4_protocol);
}

static inline struct fwx_ct_bucket *fwx_bucket_of(const struct nf_conn *ct)
{
	return &fwx_buckets[((unsigned long)ct >> 4) & (FWX_CT_BUCKETS - 1)];
}

static inline bool fwx_entry_expired(const struct fwx_ct_entry *e)
{
	return time_after(jiffies, e->stamp + FWX_CT_TTL);
}

static struct fwx_ct_entry *fwx_find(struct fwx_ct_bucket *b,
				     const struct nf_conn *ct, u32 th)
{
	struct fwx_ct_entry *e;

	hlist_for_each_entry(e, &b->head, node) {
		if (e->ct == ct && e->tuple_hash == th)
			return e;
	}
	return NULL;
}

static struct fwx_ct_entry *fwx_get_slot(struct fwx_ct_bucket *b,
					 const struct nf_conn *ct, u32 th)
{
	struct fwx_ct_entry *e, *victim = NULL, *free_slot = NULL;
	unsigned int count = 0;

	hlist_for_each_entry(e, &b->head, node) {
		count++;
		if (e->ct == ct && e->tuple_hash == th)
			return e;
		if (e->ct == NULL)
			free_slot = e;
		if (!victim || time_after(victim->stamp, e->stamp))
			victim = e;
	}

	e = free_slot;
	if (!e && count < FWX_CT_PER_BUCKET) {
		/* 槽位在初始化时已全部挂到各自桶里，count 满才需要淘汰 */
		e = NULL;
	}
	if (!e)
		e = victim;

	if (!e)
		return NULL;

	e->ct = ct;
	e->tuple_hash = th;
	e->stamp = jiffies;
	memset(&e->st, 0, sizeof(e->st));
	return e;
}

/* 若条目已老化，先清空再复用，避免把旧连接的分类结果带到新连接 */
static struct fwx_ct_entry *fwx_lookup(struct fwx_ct_bucket *b,
				       const struct nf_conn *ct, u32 th)
{
	struct fwx_ct_entry *e = fwx_find(b, ct, th);

	if (e && fwx_entry_expired(e)) {
		memset(&e->st, 0, sizeof(e->st));
		e->stamp = jiffies;
	}
	return e;
}

static void fwx_slot_init(struct fwx_ct_entry *e)
{
	e->ct = NULL;
	e->tuple_hash = 0;
	e->stamp = jiffies;
	memset(&e->st, 0, sizeof(e->st));
}

int fwx_ct_store_init(void)
{
	unsigned int i;
	unsigned int b;

	fwx_entries = kcalloc(FWX_CT_BUCKETS * FWX_CT_PER_BUCKET,
			      sizeof(*fwx_entries), GFP_KERNEL);
	if (!fwx_entries)
		return -ENOMEM;

	for (b = 0; b < FWX_CT_BUCKETS; b++) {
		spin_lock_init(&fwx_buckets[b].lock);
		INIT_HLIST_HEAD(&fwx_buckets[b].head);
	}

	for (i = 0; i < FWX_CT_BUCKETS * FWX_CT_PER_BUCKET; i++) {
		fwx_slot_init(&fwx_entries[i]);
		fwx_entries[i].ct = NULL;
		/* 空槽用 ct == NULL 标记，但仍按指针哈希分桶 */
		hlist_add_head(&fwx_entries[i].node,
			       &fwx_buckets[i % FWX_CT_BUCKETS].head);
	}
	return 0;
}

void fwx_ct_store_exit(void)
{
	kfree(fwx_entries);
	fwx_entries = NULL;
}

void fwx_ct_load(struct nf_conn *ct, const flow_info_t *flow,
		 struct fwx_ct_state *st)
{
	struct fwx_ct_bucket *b;
	struct fwx_ct_entry *e;
	u32 th;

	if (!ct || !flow || !st || !fwx_entries)
		return;

	th = fwx_tuple_hash(flow);
	b = fwx_bucket_of(ct);

	spin_lock_bh(&b->lock);
	e = fwx_lookup(b, ct, th);
	if (!e)
		e = fwx_get_slot(b, ct, th);
	if (e) {
		e->stamp = jiffies;
		*st = e->st;
	} else {
		memset(st, 0, sizeof(*st));
	}
	spin_unlock_bh(&b->lock);
}

void fwx_ct_store_flags(struct nf_conn *ct, const flow_info_t *flow,
			const struct fwx_ct_state *st)
{
	struct fwx_ct_bucket *b;
	struct fwx_ct_entry *e;
	u32 th;

	if (!ct || !flow || !st || !fwx_entries)
		return;

	th = fwx_tuple_hash(flow);
	b = fwx_bucket_of(ct);

	spin_lock_bh(&b->lock);
	e = fwx_lookup(b, ct, th);
	if (!e)
		e = fwx_get_slot(b, ct, th);
	if (e) {
		e->st.app_id = st->app_id;
		e->st.match_status = st->match_status;
		e->st.action = st->action;
		e->stamp = jiffies;
	}
	spin_unlock_bh(&b->lock);
}

void fwx_ct_store_host(struct nf_conn *ct, const flow_info_t *flow,
		       const char *host, unsigned int len)
{
	struct fwx_ct_bucket *b;
	struct fwx_ct_entry *e;
	u32 th;

	if (!ct || !flow || !host || len >= sizeof(((struct fwx_ct_state *)0)->host))
		return;
	if (!fwx_entries)
		return;

	th = fwx_tuple_hash(flow);
	b = fwx_bucket_of(ct);

	spin_lock_bh(&b->lock);
	e = fwx_lookup(b, ct, th);
	if (!e)
		e = fwx_get_slot(b, ct, th);
	if (e) {
		memcpy(e->st.host, host, len);
		e->st.host[len] = '\0';
		e->stamp = jiffies;
	}
	spin_unlock_bh(&b->lock);
}