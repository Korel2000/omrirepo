/*
 * outlooknoads — part of omrirepo by Omri Guez.
 * Copyright (c) 2026 Omri Guez. All rights reserved.
 * Source-available: no redistribution or republishing without written
 * permission; credit to Omri Guez must be retained. See LICENSE.
 */

#include "../Guard.h"
#include <assert.h>
#include <stdio.h>
int main(void){ ona_guard g={0,0,0};
 for(int i=0;i<20;i++){ona_guard_launch(&g);ona_guard_ok(&g);} assert(g.level==0);          // healthy
 ona_guard_launch(&g);ona_guard_launch(&g);ona_guard_ok(&g);ona_guard_launch(&g);assert(g.level==0&&!g.strikes); ona_guard_ok(&g); // one crash
 ona_guard_launch(&g);ona_guard_launch(&g);ona_guard_launch(&g);assert(g.level==1);          // 2 crashes
 ona_guard_launch(&g);ona_guard_launch(&g);assert(g.level==2);                               // 2 more: off
 for(int i=0;i<9;i++)ona_guard_launch(&g); assert(g.level==2); ona_guard_ok(&g);ona_guard_launch(&g);assert(g.level==2);
 g.level=77;ona_guard_launch(&g);assert(g.level==2); puts("guard passed"); }
