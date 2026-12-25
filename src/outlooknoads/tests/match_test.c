/*
 * outlooknoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Match.h"
#include <stdio.h>
int main(void){ int bad=0;
#define T(e) do{ if(!(e)){bad++;printf("FAIL %s\n",#e);} }while(0)
 T(ona_blocked_host("adnxs.com")); T(ona_blocked_host("msft-ssp.adnxs.com")); T(ona_blocked_host("ADSDK.bing.net")); T(ona_blocked_host("outlookads.live.com."));
 const char*ok[]={"outlook.office365.com","outlook.live.com","login.live.com","login.microsoftonline.com","graph.microsoft.com","substrate.office.com","www.bing.com","notadnxs.com","adnxs.com.evil.org","live.com","","imap.gmail.com",0};
 for(int i=0;ok[i];i++) if(ona_blocked_host(ok[i])){bad++;printf("FAIL %s\n",ok[i]);}
 T(!ona_blocked_host(0)); T(!ona_ad_class(0));
 T(ona_ad_class("Outlook.NativeAdCell")); T(ona_ad_class("AdMessageCell")); T(ona_ad_class("InboxAdsCell")); T(ona_ad_class("AdvertisementCell")); T(ona_ad_class("MessageListAd"));
 const char*k[]={"AddressCell","AddAccountCell","AdminCell","MessageCell","UITableViewCell","AdaptiveCardCell","ReadCell","ThreadCell","DownloadCell","AdjustCell","CalendarAddCell","LoadMoreCell","_TtC7Outlook11MessageCell",0};
 for(int i=0;k[i];i++) if(ona_ad_class(k[i])){bad++;printf("FAIL %s\n",k[i]);}
 printf(bad?"%d failed\n":"all passed\n",bad); return bad; }
