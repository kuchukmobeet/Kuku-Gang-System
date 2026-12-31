// Load both actual readers into a disposable process. No target or pool access.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <vise.h>
#include <cassert>
#include <cstdio>
#include <string_view>
#include <cstring>

using namespace std::literals;
namespace {
std::string_view view(vise_str_view_t s) { return {s.data,s.len}; }
struct Channel {
    vise_event_fn callback{};
    void* user{};
    std::string_view name,reply;
    unsigned calls{};
    bool wrongBuild{};
    HMODULE module{};
    vise_plugin_shutdown_fn shutdown{};
    vise_host_api_v1 api{};
};
vise_status_t VISE_CALL target(void* ctx,vise_target_image_info_v1* out) {
    assert(out->size==sizeof(*out));
    *out={sizeof(*out),0x6AF783D4,1,184995840,{"1.0.2.1",7}};
    if (static_cast<Channel*>(ctx)->wrongBuild) ++out->coff_timestamp;
    return VISE_OK;
}
vise_status_t VISE_CALL subscribe(void* ctx,vise_str_view_t name,vise_event_fn fn,void* user,vise_handle_t* id) {
    auto& c=*static_cast<Channel*>(ctx);
    assert(!c.callback && view(name)==c.name);
    c.callback=fn;
    c.user=user;
    *id={1,7};
    return VISE_OK;
}
vise_status_t VISE_CALL unsubscribe(void* ctx,vise_handle_t id) {
    auto& c=*static_cast<Channel*>(ctx);
    assert(c.callback && id.id==1 && id.generation==7);
    c.callback=nullptr;
    return VISE_OK;
}
vise_status_t VISE_CALL emit(void* ctx,vise_str_view_t name,vise_str_view_t body,uint32_t flags) {
    auto& c=*static_cast<Channel*>(ctx);
    assert(flags==VISE_EVENT_EMIT_EXCLUDE_SELF && view(name)==c.reply);
    assert(view(body)==(c.reply=="kuku.generation.v1.reply"sv ? "\"ped-0.3.0\""sv : "\"object-0.3.0\""sv));
    ++c.calls;
    return VISE_OK;
}
template<class T> T symbol(HMODULE module,const char* key) {
    auto addr=GetProcAddress(module,key);
    assert(addr);
    T fn{};
    static_assert(sizeof(fn)==sizeof(addr));
    std::memcpy(&fn,&addr,sizeof(fn));
    return fn;
}
void start(Channel& c,bool object) {
    c.name=object ? "kuku.object.generation.v1.read" : "kuku.generation.v1.read";
    c.reply=object ? "kuku.object.generation.v1.reply" : "kuku.generation.v1.reply";
    c.module=LoadLibraryW(object ? L".\\KukuObjectGeneration.asi" : L".\\KukuGeneration.asi");
    assert(c.module);
    auto init=symbol<vise_plugin_entry_fn>(c.module,"vise_plugin_init");
    c.shutdown=symbol<vise_plugin_shutdown_fn>(c.module,"vise_plugin_shutdown");
    auto& api=c.api;
    api.size=sizeof(api);
    api.abi_major=VISE_ABI_MAJOR;
    api.abi_minor=VISE_ABI_MINOR;
    api.ctx=&c;
    api.target_image=target;
    api.subscribe_event=subscribe;
    api.unsubscribe_event=unsubscribe;
    vise_plugin_info_v1 info{};
    assert(init(&api,&info)==VISE_ERR_UNAVAILABLE);
    api.emit_event=emit;
    --api.abi_minor;
    assert(init(&api,&info)==VISE_ERR_ABI_MISMATCH);
    ++api.abi_minor;
    c.wrongBuild=true;
    assert(init(&api,&info)==VISE_ERR_NOT_SUPPORTED && !c.callback);
    c.wrongBuild=false;
    assert(init(&api,&info)==VISE_OK && c.callback);
    assert(view(info.name)==(object ? "KukuObjectGeneration"sv : "KukuGeneration"sv));
    assert(view(info.version)=="0.3.0");
}
void ping(Channel& c) {
    auto n=c.calls;
    vise_str_view_t name{c.name.data(),c.name.size()};
    c.callback(c.user,name,{"bad",3});
    assert(c.calls==n);
    c.callback(c.user,name,{"\"ping-v1\"",9});
    assert(c.calls==n+1);
}
}
int main() {
    Channel ped{},object{};
    start(ped,false);
    start(object,true);
    ping(ped);
    ping(object);
    object.shutdown(&object.api);
    assert(!object.callback && FreeLibrary(object.module));
    ping(ped);
    ped.shutdown(&ped.api);
    assert(!ped.callback && FreeLibrary(ped.module));
    std::puts("PASS both ASI exports, ABI, target, subscriptions, versioned ping and independent shutdown");
}
