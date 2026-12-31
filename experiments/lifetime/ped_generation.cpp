// Experimental x64 VISE 1.2.0 plugin. Build 1.0.2.1 only.
// Layout and read-only GUID calls: VISE v1.2.0 core/include/vise/entity_pools.hpp
// and core/src/entity_pools.cpp. No hooks, entity changes or address export.
#include <vise.h>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <excpt.h>

namespace {
static_assert(sizeof(uintptr_t)==8 && VISE_ABI_MAJOR==1 && VISE_ABI_MINOR==11);
using Address=uintptr_t;
// Build a separate opt-in reader for an exact tracked object handle.
// No pool enumeration, fallback nearest-object lookup or shared channels.
#ifdef KUKU_OBJECT_READER
constexpr unsigned stride=0x110,kind=4,capacityLimit=65536;
constexpr Address globalRva=0x0ABBE2E8;
constexpr char pluginName[]="KukuObjectGeneration";
constexpr char readEvent[]="kuku.object.generation.v1.read";
constexpr char replyEvent[]="kuku.object.generation.v1.reply";
#else
constexpr unsigned stride=0x100,kind=3,capacityLimit=16384;
constexpr Address globalRva=0x0ABB6918;
constexpr char pluginName[]="KukuGeneration";
constexpr char readEvent[]="kuku.generation.v1.read";
constexpr char replyEvent[]="kuku.generation.v1.reply";
#endif
struct alignas(16) Guid { unsigned char bytes[16]; };
struct Layout {
    Address pool, storage, slots;
    uint32_t capacity;
    bool operator==(const Layout&) const = default;
};
struct Sample { unsigned slot, generation; };
using Resolve=Address (*)(const Guid*);
using Reverse=void (*)(void*, Guid*, int);
struct Reader {
    Address poolGlobal;
    Resolve resolve;
    Reverse reverse;
    Layout pinned{};
    bool stopped=false;

    template<class T> static T load(Address a) {
        return *reinterpret_cast<const volatile T*>(a);
    }
    Layout layout() const {
        const auto p=load<Address>(poolGlobal);
        if (p<65536 || load<uint32_t>(p+8)!=stride || load<uint32_t>(p+48)!=0x1ffff) return {};
        return {p,load<Address>(p),load<Address>(p+40),load<uint32_t>(p+12)};
    }
    bool read(const Guid& id, Sample& out, bool* absent=nullptr) {
        if (absent) *absent=false;
        if (stopped) return false;
        __try {
            const auto before=layout();
            if (pinned.pool && before!=pinned) { stopped=true; return false; }
            if (before.storage<65536 || before.slots<65536 ||
                !before.capacity || before.capacity>capacityLimit) return false;
            const auto entity=resolve(&id);
            if (!entity) {
                // A slot mismatch or failed read must never attest absence.
                if (absent && pinned.pool && !resolve(&id) && layout()==before) *absent=true;
                return false;
            }
            if (entity<before.storage) return false;
            const auto delta=entity-before.storage;
            if (delta%stride || delta/stride>=before.capacity) return false;
            const auto index=static_cast<unsigned>(delta/stride);
            const auto word=before.slots+index*4;
            const auto state=load<uint32_t>(word);
            if ((state&0x1ffff)!=0x1ffff || load<uint8_t>(entity+48)!=kind) return false;
            Guid check{};
            reverse(reinterpret_cast<void*>(entity),&check,2); // non-registering lookup
            if (std::memcmp(&id,&check,sizeof(id)) || resolve(&check)!=entity ||
                load<uint32_t>(word)!=state || layout()!=before) return false;
            pinned=before;
            out={index,(state&0x07fe0000u)>>17};
            return true;
        } __except(EXCEPTION_EXECUTE_HANDLER) {
            stopped=true;
            return false;
        }
    }
};
Reader reader{};
vise_handle_t subscription{};
template<size_t N> constexpr vise_str_view_t text(const char (&s)[N]) { return {s,N-1}; }
bool matches(const vise_target_image_info_v1& t) {
    return t.base_address && t.image_size==184995840 && t.coff_timestamp==0x6AF783D4 &&
        t.build.len==7 && t.build.data && !std::memcmp(t.build.data,"1.0.2.1",7);
}

// JSON string with 8 uppercase hex sequence digits and the 16-byte GUID in byte order.
bool decode(vise_str_view_t body,Guid& id) {
    if (!body.data || body.len!=42 || body.data[0]!='"' || body.data[41]!='"') return false;
    unsigned value=0,any=0;
    for (unsigned i=0;i<40;++i) {
        char c=body.data[i+1];
        if (c>='0' && c<='9') value=value*16+(c-'0');
        else if (c>='A' && c<='F') value=value*16+(c-'A'+10);
        else return false;
        if (i%2) {
            if (i>=8) { id.bytes[(i-8)/2]=static_cast<unsigned char>(value); any|=value; }
            value=0;
        }
    }
    return any!=0;
}

void VISE_CALL query(void* user,vise_str_view_t,vise_str_view_t body) {
    auto* host=static_cast<const vise_host_api_v1*>(user);
    // Subscription readiness only. Never touch a pool to answer this message.
    constexpr auto ping=text("\"ping-v1\"");
    if (body.data && body.len==ping.len && !std::memcmp(body.data,ping.data,ping.len)) {
        if (!reader.stopped)
            host->emit_event(host->ctx,text(replyEvent),kind==4 ? text("\"object-0.3.0\"") : text("\"ped-0.3.0\""),
                VISE_EVENT_EMIT_EXCLUDE_SELF);
        return;
    }
    Guid id{};
    if (!decode(body,id)) return;
    Sample sample{};
    bool absent=false;
    const bool ok=reader.read(id,sample,&absent);
    const char* failure=kind==4 && !absent ? "unknown" : "missing";
    char reply[64]{};
    int count=ok ? std::snprintf(reply,sizeof(reply),"\"%.40s:%04X:%03X\"",body.data+1,sample.slot,sample.generation)
                 : std::snprintf(reply,sizeof(reply),"\"%.40s:%s\"",body.data+1,failure);
    if (count>0 && static_cast<size_t>(count)<sizeof(reply))
        host->emit_event(host->ctx,text(replyEvent),{reply,static_cast<size_t>(count)},VISE_EVENT_EMIT_EXCLUDE_SELF);
}
} // namespace

VISE_PLUGIN_ENTRY(const vise_host_api_v1* host,vise_plugin_info_v1* info) {
    if (!info || !vise_host_compatible(host)) return VISE_ERR_ABI_MISMATCH;
    if (!host->target_image || !host->subscribe_event || !host->unsubscribe_event || !host->emit_event)
        return VISE_ERR_UNAVAILABLE;
    *info={sizeof(*info),VISE_ABI_MAJOR,VISE_ABI_MINOR,text(pluginName),text("0.3.0"),text("Kuku")};
    vise_target_image_info_v1 target{};
    target.size=sizeof(target);
    if (host->target_image(host->ctx,&target)!=VISE_OK || !matches(target)) return VISE_ERR_NOT_SUPPORTED;
    const auto base=target.base_address;
    reader={base+globalRva,reinterpret_cast<Resolve>(base+0x004372D0),reinterpret_cast<Reverse>(base+0x002A6520)};
    return host->subscribe_event(host->ctx,text(readEvent),query,
        const_cast<vise_host_api_v1*>(host),&subscription);
}

VISE_PLUGIN_SHUTDOWN(const vise_host_api_v1* host) {
    reader.stopped=true;
    if (vise_handle_valid(subscription)) host->unsubscribe_event(host->ctx,subscription);
    subscription={};
}
