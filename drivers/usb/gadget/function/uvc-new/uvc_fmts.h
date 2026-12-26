/* SPDX-License-Identifier: GPL-2.0 */
/* Minimal 5.4 compatibility shim for uvc-new (replaces linux/usb/uvc.h) */
#ifndef _UVC_NEW_FMTS_H_
#define _UVC_NEW_FMTS_H_

#include <linux/string.h>
#include <linux/types.h>
#include <linux/videodev2.h>

#define UVC_GUID_FORMAT_MJPEG \
	{ 'M',  'J',  'P',  'G', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}
#define UVC_GUID_FORMAT_YUY2 \
	{ 'Y',  'U',  'Y',  '2', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}
#define UVC_GUID_FORMAT_NV12 \
	{ 'N',  'V',  '1',  '2', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}
#define UVC_GUID_FORMAT_YV12 \
	{ 'Y',  'V',  '1',  '2', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}
#define UVC_GUID_FORMAT_I420 \
	{ 'I',  '4',  '2',  '0', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}
#define UVC_GUID_FORMAT_UYVY \
	{ 'U',  'Y',  'V',  'Y', 0x00, 0x00, 0x10, 0x00, \
	 0x80, 0x00, 0x00, 0xaa, 0x00, 0x38, 0x9b, 0x71}

struct uvc_format_desc {
	char *name;
	u8 guid[16];
	u32 fcc;
};

static const struct uvc_format_desc uvc_new_fmts[] = {
	{
		.name	= "YUV 4:2:2 (YUYV)",
		.guid	= UVC_GUID_FORMAT_YUY2,
		.fcc	= V4L2_PIX_FMT_YUYV,
	},
	{
		.name	= "YUV 4:2:0 (NV12)",
		.guid	= UVC_GUID_FORMAT_NV12,
		.fcc	= V4L2_PIX_FMT_NV12,
	},
	{
		.name	= "MJPEG",
		.guid	= UVC_GUID_FORMAT_MJPEG,
		.fcc	= V4L2_PIX_FMT_MJPEG,
	},
	{
		.name	= "YVU 4:2:0 (YV12)",
		.guid	= UVC_GUID_FORMAT_YV12,
		.fcc	= V4L2_PIX_FMT_YVU420,
	},
	{
		.name	= "YUV 4:2:0 (I420)",
		.guid	= UVC_GUID_FORMAT_I420,
		.fcc	= V4L2_PIX_FMT_YUV420,
	},
	{
		.name	= "YUV 4:2:2 (UYVY)",
		.guid	= UVC_GUID_FORMAT_UYVY,
		.fcc	= V4L2_PIX_FMT_UYVY,
	},
};

static inline const struct uvc_format_desc *uvc_format_by_guid(const u8 guid[16])
{
	unsigned int i;

	for (i = 0; i < ARRAY_SIZE(uvc_new_fmts); i++) {
		if (memcmp(guid, uvc_new_fmts[i].guid, 16) == 0)
			return &uvc_new_fmts[i];
	}
	return NULL;
}

#endif /* _UVC_NEW_FMTS_H_ */
