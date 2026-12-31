#pragma once
#include <cstdint>
#include <array>

// Story build 1.0.2.1 only. Layout from VISE v1.2.0 core/src/game_ui.cpp
// (pause_visibility_thunk). A hidden main list is never proof of gameplay.
namespace kuku {
enum class Menu { unknown, hidden, visible };
using Addr = std::uint64_t;
struct Row { std::uint32_t id, pad; Addr component; };
struct Header { Addr rows; std::uint16_t count; };
struct Flags { std::uint32_t mask; std::uint16_t hidden; std::uint8_t state; };
static_assert(sizeof(Row)==16 && sizeof(Flags)==8);
constexpr Addr managerSlot=0x0999ABD8;
constexpr std::uint32_t menuKey=0x01C46AD2;
inline bool valid(Addr p) { return p>=65536 && p<0x7fffffff0000ULL && p%8==0; }
struct Sample {
    Addr manager{},rows{},component{};
    std::uint16_t count{};
    Menu menu=Menu::unknown;
    bool operator==(const Sample&) const = default;
};

template<class Read> Sample sample(Addr image, Read& read) {
    Addr manager{};
    Header table{};
    std::array<Row,512> entries{};
    if (!valid(image) || !read(image+managerSlot,&manager,sizeof(manager)) || !valid(manager)
        || !read(manager+0x20,&table,10) || !valid(table.rows) || !table.count
        || table.count>entries.size() || !read(table.rows,entries.data(),sizeof(Row)*table.count)) return {};
    Addr component{};
    for (unsigned i=0;i<table.count;++i) {
        if (entries[i].id!=menuKey) continue;
        if (component || !valid(entries[i].component)) return {};
        component=entries[i].component;
    }
    Flags f{};
    if (!component || !read(component+0x34,&f,7)) return {};
    Menu menu=Menu::unknown;
    if (f.state==1) menu=Menu::hidden;
    if (f.state==2 && !f.hidden && ((f.mask&2) || !(f.mask&1))) menu=Menu::visible;
    return {manager,table.rows,component,table.count,menu};
}

template<class Read> Menu stable(Addr image, Read& read) {
    auto a=sample(image,read);
    if (a.menu==Menu::unknown || sample(image,read)!=a) return Menu::unknown;
    return a.menu;
}

// Single writer on the HUD thread. A missed observation breaks continuity
// even when the main list is hidden both before and after the gap.
struct History {
    Menu menu=Menu::unknown;
    std::uint64_t at=0,epoch=0;
    void observe(std::uint64_t now,Menu value) {
        if (!at || now<at || now-at>=250 || value!=menu) ++epoch;
        at=now;
        menu=value;
    }
    Menu current(std::uint64_t now) const {
        if (!at || now<at || now-at>=250) return Menu::unknown;
        return menu;
    }
};
}
