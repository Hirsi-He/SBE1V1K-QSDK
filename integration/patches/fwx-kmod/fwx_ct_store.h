/* SPDX-License-Identifier: GPL-2.0 */
/*
 * fwx_ct_store.h - 每连接（conntrack）状态的模块内存储
 *
 * FanchmWRT 原版通过内核补丁给 struct nf_conn 增加 fwx_data 字段。
 * SBE1V1K 使用 QSDK 预编译内核/nf 模块（ecm、nss-ppe 等），不能改变
 * nf_conn 布局。这里用模块内部的哈希表保存同样的状态，键为
 * (nf_conn 指针, 五元组哈希)，既不依赖内核补丁，也不需要 hook
 * conntrack 生命周期。
 */
#ifndef _FWX_CT_STORE_H
#define _FWX_CT_STORE_H

#include <linux/types.h>
#include <net/netfilter/nf_conntrack.h>
#include "fwx.h"

struct fwx_ct_state {
	u32 app_id;
	u32 match_status;
	u8 action;
	char host[32];
};

int fwx_ct_store_init(void);
void fwx_ct_store_exit(void);

/* 读取（不存在时创建一条零状态记录） */
void fwx_ct_load(struct nf_conn *ct, const flow_info_t *flow,
		 struct fwx_ct_state *st);

/* 只回写分类结果（app_id / match_status / action），不动 host */
void fwx_ct_store_flags(struct nf_conn *ct, const flow_info_t *flow,
			const struct fwx_ct_state *st);

/* 回写 host（用于 URL 去重） */
void fwx_ct_store_host(struct nf_conn *ct, const flow_info_t *flow,
		       const char *host, unsigned int len);

#endif /* _FWX_CT_STORE_H */