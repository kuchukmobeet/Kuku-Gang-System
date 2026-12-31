// Experimental VISE 1.2.0 adapter. HUD observes only the main list.
// Never run game natives or publish events on the render thread.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <vise.h>
#include <cstdio>
#include <cstring>
#include "visibility.hpp"

namespace {
using namespace kuku;
static_assert(sizeof(void*)==8 && VISE_ABI_MAJOR==1 && VISE_ABI_MINOR==11);
SRWLOCK guard=SRWLOCK_INIT;
History history{};
Addr base{};
vise_handle_t hud{},events{};
template<size_t N> constexpr vise_str_view_t str(const char (&s)[N]) {return {s,N-1};}

bool readUi(Addr p,void* out,size_t n) noexcept {
    __try {
        std::memcpy(out,reinterpret_cast<const void*>(p),n);
        return true;
    } __except(EXCEPTION_EXECUTE_HANDLER) {return false;}
}
void VISE_CALL frame(void*,const vise_draw_api_v1*) {
    auto value=stable(base,readUi);
    AcquireSRWLockExclusive(&guard);
    history.observe(GetTickCount64(),value);
    ReleaseSRWLockExclusive(&guard);
}
void VISE_CALL query(void* ctx,vise_str_view_t,vise_str_view_t body) {
    if (!body.data || body.len!=10 || body.data[0]!='"' || body.data[9]!='"') return;
    for (unsigned i=1;i<=8;++i) if (body.data[i]<'0' || body.data[i]>'9') return;
    AcquireSRWLockShared(&guard);
    const auto snapshot=history;
    ReleaseSRWLockShared(&guard);
    const auto menu=snapshot.current(GetTickCount64());
    const char* name=menu==Menu::visible?"visible":menu==Menu::hidden?"hidden":"unknown";
    char msg[64]{};
    const int n=std::snprintf(msg,sizeof(msg),"\"%.8s:%s:%llu\"",body.data+1,name,snapshot.epoch);
    auto* host=static_cast<const vise_host_api_v1*>(ctx);
    if (n>0 && static_cast<size_t>(n)<sizeof(msg))
        host->emit_event(host->ctx,str("kuku.pause.v1.reply"),{msg,static_cast<size_t>(n)},VISE_EVENT_EMIT_EXCLUDE_SELF);
}
}
VISE_PLUGIN_ENTRY(const vise_host_api_v1* host,vise_plugin_info_v1* info) {
    if (!info || !vise_host_compatible(host)) return VISE_ERR_ABI_MISMATCH;
    if (!host->target_image || !host->register_hud || !host->unregister_hud ||
        !host->subscribe_event || !host->unsubscribe_event || !host->emit_event) return VISE_ERR_UNAVAILABLE;
    *info={sizeof(*info),VISE_ABI_MAJOR,VISE_ABI_MINOR,str("KukuPause"),str("0.1.0"),str("Kuku")};
    vise_target_image_info_v1 t{};
    t.size=sizeof(t);
    if (host->target_image(host->ctx,&t)!=VISE_OK || !kuku::valid(t.base_address)
        || t.image_size!=184995840 || t.coff_timestamp!=0x6AF783D4 || t.build.len!=7
        || !t.build.data || std::memcmp(t.build.data,"1.0.2.1",7)) return VISE_ERR_NOT_SUPPORTED;
    base=t.base_address;
    history={};
    auto status=host->register_hud(host->ctx,frame,nullptr,&hud);
    if (status!=VISE_OK) return status;
    status=host->subscribe_event(host->ctx,str("kuku.pause.v1.read"),query,
        const_cast<vise_host_api_v1*>(host),&events);
    if (status!=VISE_OK) { host->unregister_hud(host->ctx,hud); hud={}; }
    return status;
}
VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    if (vise_handle_valid(events)) host->unsubscribe_event(host->ctx,events);
    if (vise_handle_valid(hud)) host->unregister_hud(host->ctx,hud);
    hud={};
    events={};
}
