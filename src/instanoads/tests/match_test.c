/*
 * instanoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Match.h"
#include <stdio.h>
int main(void){int bad=0;const char*y[]={"IGAdItem","IGSundialAdItem","IGStoryAdsManager","_TtC6IGFeed8IGAdUnit",0},*n[]={"IGMedia","IGFeedItem","IGAddress","IGStoryDataController","IGSundialNetegoItem","IGAdminTool","IGThreadItem","IGLoadMoreItem","IGEndOfFeedDemarcatorModel","IGSpinnerLabelViewModel","IGDiscoveryGridItem","IGPostCreationManager",0};
for(int i=0;y[i];i++)if(!ina_ad_class(y[i])){bad++;puts(y[i]);}for(int i=0;n[i];i++)if(ina_ad_class(n[i])){bad++;puts(n[i]);}
puts(bad?"failed":"all passed");return bad;}
