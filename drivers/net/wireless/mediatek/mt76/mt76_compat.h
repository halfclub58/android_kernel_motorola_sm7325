/* SPDX-License-Identifier: ISC */
/*
 * Local Linux 5.4 compatibility shims for backported mt76 / mt7921u.
 * Keeps include/net/mac80211.h, include/net/cfg80211.h, and kernel headers
 * untouched to preserve vendor kABI CRCs.
 */
#ifndef __MT76_COMPAT_H
#define __MT76_COMPAT_H

#include <linux/version.h>

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 16, 0)
/* Minimal stub for MediaTek WED (PCIe Ethernet offload, unused on USB). */
struct mtk_wed_device {
	unsigned long unused;
};

static inline bool mtk_wed_device_active(struct mtk_wed_device *dev)
{
	return false;
}

static inline void mtk_wed_device_detach(struct mtk_wed_device *dev)
{
}

static inline void mtk_wed_device_irq_set_mask(struct mtk_wed_device *dev,
					       u32 mask)
{
}

static inline u32 mtk_wed_device_reg_read(struct mtk_wed_device *dev, u32 reg)
{
	return 0;
}

static inline void mtk_wed_device_reg_write(struct mtk_wed_device *dev,
					    u32 reg, u32 val)
{
}

static inline int mtk_wed_device_tx_ring_setup(struct mtk_wed_device *dev,
					       int ring, void __iomem *regs)
{
	return -ENODEV;
}

static inline int mtk_wed_device_txfree_ring_setup(struct mtk_wed_device *dev,
						   void __iomem *regs)
{
	return -ENODEV;
}
#else
#include <linux/soc/mediatek/mtk_wed.h>
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 10, 0)
/* 802.3 TX encap / RX decap offload flags did not exist on Linux 5.4. */
#ifndef IEEE80211_TX_CTL_HW_80211_ENCAP
#define IEEE80211_TX_CTL_HW_80211_ENCAP	0
#endif
#ifndef RX_FLAG_8023
#define RX_FLAG_8023			0
#endif
#ifndef IEEE80211_HE_MAC_CAP3_MAX_AMPDU_LEN_EXP_EXT_3
#define IEEE80211_HE_MAC_CAP3_MAX_AMPDU_LEN_EXP_EXT_3 \
	IEEE80211_HE_MAC_CAP3_MAX_AMPDU_LEN_EXP_RESERVED
#endif
#ifndef IEEE80211_HE_MAC_CAP4_AMSDU_IN_AMPDU
#define IEEE80211_HE_MAC_CAP4_AMSDU_IN_AMPDU \
	IEEE80211_HE_MAC_CAP4_AMDSU_IN_AMPDU
#endif
#ifndef IEEE80211_HE_PHY_CAP7_POWER_BOOST_FACTOR_SUPP
#define IEEE80211_HE_PHY_CAP7_POWER_BOOST_FACTOR_SUPP \
	IEEE80211_HE_PHY_CAP7_POWER_BOOST_FACTOR_AR
#endif
#ifndef IEEE80211_AMPDU_TX_START_IMMEDIATE
#define IEEE80211_AMPDU_TX_START_IMMEDIATE IEEE80211_AMPDU_TX_START
#endif
static inline void mt76_ieee80211_disconnect(struct ieee80211_vif *vif,
					     bool reconnect)
{
	ieee80211_connection_loss(vif);
}
#define ieee80211_disconnect mt76_ieee80211_disconnect
#ifndef ieee80211_beacon_cntdwn_is_complete
#define ieee80211_beacon_cntdwn_is_complete ieee80211_csa_is_complete
#endif
#endif

#if LINUX_VERSION_CODE < KERNEL_VERSION(5, 11, 0)
struct cfg80211_sar_specs;
#endif

#endif /* __MT76_COMPAT_H */
