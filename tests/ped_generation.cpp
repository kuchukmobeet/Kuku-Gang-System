// Compile separately. This exercises the plugin on synthetic memory only.
#include "../experiments/lifetime/ped_generation.cpp"
#include <cassert>

namespace {
alignas(16) unsigned char entities[stride*2]{};
uint32_t states[2]={0,0x1ffff};
Guid expected{{1}};
bool recycle=false,badGuid=false;
bool gone=false;
Address resolveMock(const Guid*) { return gone ? 0 : reinterpret_cast<Address>(entities+stride); }
void reverseMock(void*,Guid* out,int mode) {
    assert(mode==2);
    *out=badGuid ? Guid{} : expected;
    if (recycle) states[1]+=1u<<17;
}
}
int main() {
    vise_target_image_info_v1 image{sizeof(image),0x6AF783D4,1,184995840,text("1.0.2.1")};
    assert(matches(image));
    image.coff_timestamp++;
    assert(!matches(image));
    Guid id{};
    assert(decode(text("\"0000000101000000000000000000000000000000\""),id));
    assert(!std::memcmp(&id,&expected,16));
    assert(!decode(text("\"0000000100000000000000000000000000000000\""),id));
    assert(!decode(text("\"000000010100000000000000000000000000000X\""),id));
    assert(!decode(text("junk"),id));
    struct Header {
        Address storage;
        uint32_t stride,capacity;
        uint64_t pad[3];
        Address slots;
        uint32_t mask;
    } pool{reinterpret_cast<Address>(entities),stride,2,{},reinterpret_cast<Address>(states),0x1ffff};
    Address global=reinterpret_cast<Address>(&pool);
    Reader r{reinterpret_cast<Address>(&global),resolveMock,reverseMock};
    Sample token{};
    bool absent=true;
    gone=true;
    assert(!r.read(expected,token,&absent) && !absent);
    gone=false;
    entities[stride+48]=kind==3 ? 4 : 3;
    assert(!r.read(expected,token));
    entities[stride+48]=kind;
    pool.stride=kind==3 ? 272 : 256;
    assert(!r.read(expected,token));
    pool.stride=stride;
    pool.capacity=capacityLimit+1;
    assert(!r.read(expected,token));
    pool.capacity=2;
    assert(r.read(expected,token) && token.slot==1 && token.generation==0);
    gone=true;
    assert(!r.read(expected,token,&absent) && absent);
    gone=false;
    states[1]=0;
    assert(!r.read(expected,token,&absent) && !absent);
    states[1]=0x3ffff;
    assert(r.read(expected,token) && token.generation==1);
    badGuid=true;
    assert(!r.read(expected,token));
    badGuid=false;
    recycle=true;
    assert(!r.read(expected,token));
    recycle=false;
    assert(r.read(expected,token) && token.generation==2);
    pool.capacity=3;
    assert(!r.read(expected,token) && r.stopped);
    pool.capacity=2;
    assert(!r.read(expected,token));
    std::printf("PASS %s synthetic type, stride, capacity, reuse, invalidation and request checks\n",pluginName);
}
