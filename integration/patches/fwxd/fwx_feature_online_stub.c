/*
 * fwx_feature_online_stub.c
 *
 * SBE1V1K / QSDK 移植用：FanchmWRT 原版 fwxd 的「在线规则库更新」
 * 依赖 libcurl + 对 fanchmwrt.com 的联网请求。本移植关闭该功能，
 * 保留相同 API 名称，避免 fwx_ubus.c / main.c 改动，也不需要静态
 * 编 libcurl/openssl。功能上等价于「在线库不可用」，本地规则库
 * （feature.cfg / feature.bin）仍然生效。
 *
 * 原始接口见 FanchmWRT package/fcm/fwxd/src/fwx_feature_online.h。
 * SPDX-License-Identifier: GPL-2.0
 */

#include <json-c/json.h>
#include "fwx.h"
#include "fwx_feature_online.h"

static struct json_object *stub_response(void)
{
	struct json_object *data = json_object_new_object();
	json_object_object_add(data, "enabled", json_object_new_boolean(0));
	json_object_object_add(data, "supported", json_object_new_boolean(0));
	return fwx_gen_api_response_data(API_CODE_SUCCESS, data);
}

int fwx_feature_online_init(void)
{
	return 0;
}

void fwx_feature_online_cleanup(void)
{
}

struct json_object *fwx_api_get_feature_online_config(struct json_object *req_obj)
{
	(void)req_obj;
	return stub_response();
}

struct json_object *fwx_api_set_feature_online_config(struct json_object *req_obj)
{
	(void)req_obj;
	return stub_response();
}

struct json_object *fwx_api_get_feature_online_list(struct json_object *req_obj)
{
	(void)req_obj;
	return stub_response();
}

struct json_object *fwx_api_start_feature_online_update(struct json_object *req_obj)
{
	(void)req_obj;
	return stub_response();
}

struct json_object *fwx_api_get_feature_online_update_status(struct json_object *req_obj)
{
	(void)req_obj;
	return stub_response();
}