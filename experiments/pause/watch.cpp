// External diagnostic for a running Tequila Native story session.
// No game calls, input, process changes or arbitrary read parameters.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <tlhelp32.h>
#include <cstdio>
#include <cstdlib>
#include <cwchar>
#include "visibility.hpp"
using namespace kuku;

static Addr target(DWORD pid) {
    const auto snap=CreateToolhelp32Snapshot(TH32CS_SNAPMODULE,pid);
    if (snap==INVALID_HANDLE_VALUE) return 0;
    MODULEENTRY32W m{};
    m.dwSize=sizeof(m);
    const bool found=Module32FirstW(snap,&m)!=FALSE;
    CloseHandle(snap);
    constexpr wchar_t suffix[]=L"\\tequila\\native\\tequila.exe";
    const auto n=std::wcslen(m.szExePath), k=std::wcslen(suffix);
    if (!found || n<=k || _wcsicmp(m.szExePath+n-k,suffix) || m.modBaseSize!=185020416) {
        std::printf("unexpected module identity (size %lu)\n",m.modBaseSize);
        return 0;
    }
    return reinterpret_cast<Addr>(m.modBaseAddr);
}
int main(int argc,char** argv) {
    static_assert(sizeof(void*)==8);
    if (argc!=3) return 1;
    DWORD pid=std::strtoul(argv[1],nullptr,10);
    unsigned seconds=std::strtoul(argv[2],nullptr,10);
    if (!pid || !seconds || seconds>180) return 1;
    auto process=OpenProcess(PROCESS_VM_READ|SYNCHRONIZE,FALSE,pid);
    if (!process) return 2;
    auto read=[&](Addr p,void* out,size_t n) {
        SIZE_T got=0;
        return ReadProcessMemory(process,reinterpret_cast<const void*>(p),out,n,&got) && got==n;
    };
    const auto base=target(pid);
    IMAGE_DOS_HEADER dos{};
    IMAGE_NT_HEADERS64 pe{};
    if (!valid(base) || !read(base,&dos,sizeof(dos)) || dos.e_magic!=IMAGE_DOS_SIGNATURE
        || dos.e_lfanew<=0 || dos.e_lfanew>4096 || !read(base+dos.e_lfanew,&pe,sizeof(pe))
        || pe.Signature!=IMAGE_NT_SIGNATURE || pe.FileHeader.Machine!=IMAGE_FILE_MACHINE_AMD64
        // Tequila's loader entry retains the wrapper size. The mapped
        // game's own header must match the independently verified VISE target.
        || pe.FileHeader.TimeDateStamp!=0x6AF783D4 || pe.OptionalHeader.SizeOfImage!=184995840) {
        CloseHandle(process);
        std::printf("unsupported game image (PE %lx, machine %x, stamp %lx, size %lu)\n",
            pe.Signature,pe.FileHeader.Machine,pe.FileHeader.TimeDateStamp,pe.OptionalHeader.SizeOfImage);
        return 3;
    }
    const auto start=GetTickCount64();
    Menu last=Menu::unknown;
    unsigned count=0;
    do {
        auto current=stable(base,read);
        if (current!=last || count%20==0) {
            SYSTEMTIME t{};
            GetLocalTime(&t);
            std::printf("%02u:%02u:%02u.%03u sample=%u menu=%s\n",t.wHour,t.wMinute,t.wSecond,
                t.wMilliseconds,count,current==Menu::visible?"visible":current==Menu::hidden?"hidden":"unknown");
            std::fflush(stdout);
        }
        last=current;
        ++count;
    } while (WaitForSingleObject(process,100)==WAIT_TIMEOUT && GetTickCount64()-start<seconds*1000ULL);
    CloseHandle(process);
}
