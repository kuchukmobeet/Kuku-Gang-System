#include "visibility.hpp"
#include <cassert>
#include <cstdio>
#include <cstring>
using namespace kuku;
int main() {
    constexpr Addr image=0x100000;
    Addr manager=0x200000;
    Header table{0x300000,2};
    Row rows[2]={{0,0,0},{menuKey,0,0x400000}};
    Flags flags{0,0,1};
    int failAt=0,calls=0;
    bool change=false;
    auto read=[&](Addr p,void* out,size_t n) {
        if (++calls==failAt) return false;
        if (p==image+managerSlot && n==8) std::memcpy(out,&manager,n);
        else if (p==manager+0x20 && n==10) std::memcpy(out,&table,n);
        else if (p==table.rows && n==sizeof(rows)) std::memcpy(out,rows,n);
        else if (p==0x400034 && n==7) {
            std::memcpy(out,&flags,n);
            if (change) flags.state=1;
        } else return false;
        return true;
    };
    assert(stable(image,read)==Menu::hidden);
    flags.state=2;
    assert(stable(image,read)==Menu::visible);
    flags.mask=1;
    assert(stable(image,read)==Menu::unknown);
    flags.mask=3;
    assert(stable(image,read)==Menu::visible);
    flags.hidden=1;
    assert(stable(image,read)==Menu::unknown);
    flags={0,0,0};
    assert(stable(image,read)==Menu::unknown);
    flags.state=2;
    change=true;
    assert(stable(image,read)==Menu::unknown);
    change=false;
    for (failAt=1;failAt<=8;++failAt) {
        calls=0;
        assert(stable(image,read)==Menu::unknown);
    }
    failAt=0;
    rows[0].id=menuKey;
    rows[0].component=0x400000;
    assert(stable(image,read)==Menu::unknown);
    rows[0].id=rows[1].id=0;
    assert(stable(image,read)==Menu::unknown);
    table.count=513;
    assert(stable(image,read)==Menu::unknown);
    manager=0;
    assert(stable(image,read)==Menu::unknown);
    History h{};
    assert(h.current(1)==Menu::unknown);
    h.observe(10,Menu::hidden);
    h.observe(20,Menu::hidden);
    assert(h.epoch==1 && h.current(21)==Menu::hidden);
    h.observe(30,Menu::visible);
    assert(h.current(33)==Menu::visible);
    h.observe(50,Menu::hidden);
    assert(h.epoch==3 && h.current(51)==Menu::hidden);
    assert(h.current(300)==Menu::unknown);
    h.observe(300,Menu::hidden);
    assert(h.epoch==4);
    h.observe(310,Menu::unknown);
    h.observe(320,Menu::hidden);
    assert(h.epoch==6 && h.current(319)==Menu::unknown);
    std::puts("PASS main menu states, interrupted reads, duplicate/missing component and malformed table");
}
