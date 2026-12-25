/*
 * noadscore — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Guard.h"
#include <assert.h>
#include <stdio.h>
int main(void){ na_guard g={0,0,0};
 for(int i=0;i<20;i++){na_guard_launch(&g);na_guard_ok(&g);} assert(g.level==0);          // healthy
 na_guard_launch(&g);na_guard_launch(&g);na_guard_ok(&g);na_guard_launch(&g);assert(g.level==0&&!g.strikes); na_guard_ok(&g); // one crash
 na_guard_launch(&g);na_guard_launch(&g);na_guard_launch(&g);assert(g.level==1);          // 2 crashes
 na_guard_launch(&g);na_guard_launch(&g);assert(g.level==2);                               // 2 more: off
 for(int i=0;i<9;i++)na_guard_launch(&g); assert(g.level==2); na_guard_ok(&g);na_guard_launch(&g);assert(g.level==2);
 g.level=77;na_guard_launch(&g);assert(g.level==2); puts("guard passed"); }
