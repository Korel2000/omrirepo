/*
 * yahoonoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Match.h"
#include <stdio.h>
int main(void){ int bad=0;
 const char*b[]={"beap.gemini.yahoo.com","gemini.yahoo.com","m.yap.yahoo.com","api.taboola.com","pr-bh.ybp.yahoo.com","googleads.g.doubleclick.net","ADS.yahoo.com.",0};
 for(int i=0;b[i];i++) if(!yna_blocked(b[i],"/")){bad++;printf("FAIL block %s\n",b[i]);}
 const char*ok[]={"mail.yahoo.com","data.mail.yahoo.com","login.yahoo.com","api.login.yahoo.com","s.yimg.com","imap.mail.yahoo.com","smtp.mail.yahoo.com","bats.video.yahoo.com","caldav.calendar.yahoo.com","yahoo.com","www.google.com","accounts.google.com","firebaseinstallations.googleapis.com","notadnxs.com","outlook.office365.com","",0};
 for(int i=0;ok[i];i++) if(yna_blocked(ok[i],"/ws/v3/mailboxes")){bad++;printf("FAIL allow %s\n",ok[i]);}
 if(!yna_blocked("mail.yahoo.com","/n/gemini_api/")||yna_blocked("example.com","/gemini_api/")||yna_blocked(0,0)||yna_blocked("mail.yahoo.com",0)){bad++;puts("FAIL path");}
 const char*c[]={"SMAdCell","YahooMail.PencilAdCell","_TtC9YahooMail12InboxAdsCell","AdvertisementCell","MessageListAd",0};
 for(int i=0;c[i];i++) if(!yna_ad_class(c[i])){bad++;printf("FAIL %s\n",c[i]);}
 const char*k[]={"AddressCell","AddAccountCell","AdminCell","MessageCell","AdaptiveCardCell","ReadCell","ThreadCell","DownloadCell","AdjustCell","CalendarAddCell","LoadMoreCell","UIAdaptiveCell",0};
 for(int i=0;k[i];i++) if(yna_ad_class(k[i])){bad++;printf("FAIL %s\n",k[i]);}
 if(yna_ad_class(0))bad++;
 const unsigned short*L[]={u"\u05DE\u05D5\u05D3\u05E2\u05D4",u" \u00B7 \u05DE\u05D5\u05D3\u05E2\u05D4\u200F",u"Sponsored",u"AD",u"Ad \u2022",0};
 const unsigned short*X[]={u"\u05D4\u05D5\u05D3\u05E2\u05D4",u"\u05DE\u05D5\u05D3\u05E2\u05D4 \u05D7\u05E9\u05D5\u05D1\u05D4",u"Adam",u"",u" \u00B7 ",u"Ad hoc meeting",u"D",0};
 for(int w=0;w<2;w++) for(int i=0;(w?X:L)[i];i++){const unsigned short*s=(w?X:L)[i];unsigned long n=0;while(s[n])n++; if(yna_ad_label(s,n)==w){bad++;printf("FAIL label %d %d\n",w,i);}}
 if(yna_ad_label(0,3))bad++;
 printf(bad?"%d failed\n":"all passed\n",bad); return bad; }
