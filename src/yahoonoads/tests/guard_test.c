/*
 * yahoonoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Guard.h"
#include <assert.h>
#include <stdio.h>
int main(void){ yna_guard g={0,0,0};
 for(int i=0;i<20;i++){yna_guard_launch(&g);yna_guard_ok(&g);} assert(g.level==0);          // healthy
 yna_guard_launch(&g);yna_guard_launch(&g);yna_guard_ok(&g);yna_guard_launch(&g);assert(g.level==0&&!g.strikes); yna_guard_ok(&g); // one crash
 yna_guard_launch(&g);yna_guard_launch(&g);yna_guard_launch(&g);assert(g.level==1);          // 2 crashes
 yna_guard_launch(&g);yna_guard_launch(&g);assert(g.level==2);                               // 2 more: off
 for(int i=0;i<9;i++)yna_guard_launch(&g); assert(g.level==2); yna_guard_ok(&g);yna_guard_launch(&g);assert(g.level==2);
 g.level=77;yna_guard_launch(&g);assert(g.level==2); puts("guard passed"); }
