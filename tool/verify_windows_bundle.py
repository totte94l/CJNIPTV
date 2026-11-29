#!/usr/bin/env python3
"""Audit a portable Windows x64 Release bundle, independently of installed VS.

Parse normal AND delay-load PE imports for every shipped EXE/DLL. Debug CRTs
are rejected even when installed on the build host. Non-OS dependencies must
be present in the bundle, and every MSVC runtime must be application-local.
"""
import argparse
import ctypes
import hashlib
import json
import ntpath
import os
import pathlib
import re
import struct

# Windows 10/11 OS components only, not Visual Studio/VC redistributables.
SYSTEM_DLLS = set('''advapi32 avicap32 avrt bcrypt bcryptprimitives cabinet cfgmgr32
clbcatq comctl32 comdlg32 combase credui crypt32 cryptbase cryptnet cryptsp
cryptui d2d1 d3d9 d3d11 d3d12 d3dcompiler_47 dbghelp dbgcore dnsapi dsound
DWrite dwmapi dxcore dxgi dxva2 gdi32 gdi32full glu32 hid imagehlp imm32
iphlpapi kernel32 kernelbase ksuser mf mfcore mfplat mfreadwrite mfsensorgroup
mfuuid mmdevapi mpr msacm32 msasn1 msdmo msimg32 msvcrt msvcp_win msvfw32 mswsock
ncrypt netapi32 normaliz nsi ntdll ole32 oleacc oleaut32 opengl32 pdh powrprof
propsys psapi rasapi32 rasman rpcrt4 rtworkq secur32 setupapi shcore shell32
shlwapi srvcli sspicli strmiids ucrtbase uiautomationcore urlmon user32 userenv usp10 uxtheme
version wbemcomn wer wevtapi win32u windowscodecs winhttp wininet winmm
winmmbase winspool wintrust winusb wkscli wldap32 wldp ws2_32 wsock32
wtsapi32 audioses audioclient'''.lower().split())
DEBUG_CRT = re.compile(r'^(?:msvc[pr]\d+.*d|vcruntime\d+.*d|vccorlib\d+.*d|concrt\d+.*d|mfc\d+.*d|vcomp\d+.*d|ucrtbased)\.dll$')
RELEASE_CRT = re.compile(r'^(?:msvc[pr]\d+.*|vcruntime\d+.*|vccorlib\d+.*|concrt\d+.*|vcomp\d+.*)\.dll$')
REQUIRED_CRT = {'msvcp140.dll', 'vcruntime140.dll', 'vcruntime140_1.dll'}


class BundleError(ValueError):
    pass


def pe_imports(data):
    """Return (machine, imports) using file-backed RVAs, with bounded reads."""
    def read(fmt, offset):
        if offset < 0 or offset + struct.calcsize(fmt) > len(data):
            raise BundleError('Truncated PE structure.')
        return struct.unpack_from(fmt, data, offset)
    if data[:2] != b'MZ':
        raise BundleError('Expected a Windows PE binary.')
    pe, = read('<I', 0x3c)
    if data[pe:pe + 4] != b'PE\0\0':
        raise BundleError('Invalid PE signature.')
    coff = pe + 4
    machine, section_count = read('<HH', coff)
    optional_size, = read('<H', coff + 16)
    optional = coff + 20
    magic, = read('<H', optional)
    if machine != 0x8664 or magic != 0x20b:
        raise BundleError('Expected x64 PE32+ binaries throughout the bundle.')
    if optional_size < 112 or section_count > 96:
        raise BundleError('Invalid PE optional header or section count.')
    read(f'<{optional_size}s', optional)
    image_base, = read('<Q', optional + 24)
    headers_size, = read('<I', optional + 60)
    directories, = read('<I', optional + 108)
    if directories > 16 or 112 + directories * 8 > optional_size:
        raise BundleError('Invalid PE data directories.')
    sections = []
    for index in range(section_count):
        entry = optional + optional_size + index * 40
        virtual_size, address, raw_size, raw_offset = read('<IIII', entry + 8)
        sections.append((address, raw_size, raw_offset))

    def offset(rva, size=1):
        if 0 <= rva < headers_size and rva + size <= min(headers_size, len(data)):
            return rva
        for address, raw_size, raw_offset in sections:
            delta = rva - address
            if 0 <= delta and delta + size <= raw_size and raw_offset + delta + size <= len(data):
                return raw_offset + delta
        raise BundleError('PE reference is outside file-backed data.')

    def name(rva):
        start = offset(rva)
        end = data.find(b'\0', start, min(len(data), start + 512))
        if end < 0:
            raise BundleError('Unterminated DLL import name.')
        offset(rva, end - start + 1)
        try:
            value = data[start:end].decode('ascii').lower()
        except UnicodeDecodeError as error:
            raise BundleError('Invalid DLL import name.') from error
        if not re.fullmatch(r'[a-z0-9_.-]+\.dll', value):
            raise BundleError('Invalid DLL import name.')
        return value

    imports = set()
    for directory, entry_size, name_index in [(1, 20, 3), (13, 32, 1)]:
        if directories <= directory:
            continue
        rva, size = read('<II', optional + 112 + directory * 8)
        if rva == 0:
            continue
        if size < entry_size or size > entry_size * 4096:
            raise BundleError('Invalid PE import table size.')
        for index in range(size // entry_size):
            fields = read('<' + 'I' * (entry_size // 4), offset(rva + index * entry_size, entry_size))
            if not any(fields):
                break
            dll_rva = fields[name_index]
            if directory == 13 and not fields[0] & 1:
                dll_rva -= image_base  # Legacy VA-based delay imports.
            imports.add(name(dll_rva))
        else:
            raise BundleError('Unterminated PE import table.')
    return machine, imports


def is_system(name):
    return name.startswith(('api-ms-win-', 'ext-ms-win-')) or name.removesuffix('.dll') in SYSTEM_DLLS


def verify_bundle(directory):
    directory = pathlib.Path(directory).resolve(strict=True)
    required = ['cjn_iptv.exe', 'flutter_windows.dll', 'data/app.so',
                'data/icudtl.dat', 'data/flutter_assets/AssetManifest.bin']
    for relative in required:
        path = directory / relative
        if not path.is_file() or path.stat().st_size == 0:
            raise BundleError(f'Missing Release bundle file: {relative}')
    if (directory / 'data/flutter_assets/kernel_blob.bin').exists():
        raise BundleError('Debug Dart kernel found; build Windows with --release.')
    binaries = {}
    for path in sorted(directory.rglob('*')):
        if path.is_symlink():
            raise BundleError('Windows bundle must not depend on external symlinks.')
        if path.is_file() and path.suffix.lower() in {'.dll', '.exe'}:
            key = path.name.lower()
            if key in binaries:
                raise BundleError(f'Ambiguous native library name: {key}')
            if path.parent != directory:
                raise BundleError(f'Native library must be beside the executable: {path.name}')
            binaries[key] = path
    missing = REQUIRED_CRT - binaries.keys()
    if missing:
        raise BundleError('Missing application-local runtime: ' + ', '.join(sorted(missing)))
    records = []
    for key, path in binaries.items():
        if DEBUG_CRT.fullmatch(key):
            raise BundleError(f'Non-redistributable debug runtime bundled: {key}')
        data = path.read_bytes()
        machine, imports = pe_imports(data)
        for dependency in sorted(imports):
            if DEBUG_CRT.fullmatch(dependency):
                raise BundleError(f'{key} imports non-redistributable debug runtime {dependency}')
            if dependency not in binaries and (RELEASE_CRT.fullmatch(dependency) or not is_system(dependency)):
                raise BundleError(f'{key} requires missing application-local dependency {dependency}')
        records.append({'name': key, 'sha256': hashlib.sha256(data).hexdigest(), 'imports': sorted(imports)})
    return {'format': 1, 'architecture': 'x64', 'nativeFiles': records,
            'runtimeFiles': sorted(key for key in binaries if RELEASE_CRT.fullmatch(key)),
            'aotSha256': hashlib.sha256((directory / 'data/app.so').read_bytes()).hexdigest()}


def verify_runtime_locations(modules, directory):
    """Check actual loader paths too: installed Visual Studio must not mask gaps."""
    root = ntpath.normcase(ntpath.abspath(str(directory)))
    found = set()
    for name, path in modules:
        name = name.lower()
        if DEBUG_CRT.fullmatch(name):
            raise BundleError(f'Debug runtime loaded: {name}')
        if RELEASE_CRT.fullmatch(name):
            if ntpath.normcase(ntpath.dirname(ntpath.abspath(str(path)))) != root:
                raise BundleError(f'Runtime loaded outside application bundle: {name}')
            found.add(name)
    if not {'msvcp140.dll', 'vcruntime140.dll'} <= found:
        raise BundleError('Could not verify the loaded application-local C++ runtime.')
    return sorted(found)


def process_modules(pid):
    if os.name != 'nt':
        raise BundleError('Loaded module inspection requires Windows.')
    from ctypes import wintypes

    class ModuleEntry(ctypes.Structure):
        _fields_ = [('dwSize', wintypes.DWORD), ('th32ModuleID', wintypes.DWORD),
                    ('th32ProcessID', wintypes.DWORD), ('GlblcntUsage', wintypes.DWORD),
                    ('ProccntUsage', wintypes.DWORD), ('modBaseAddr', ctypes.c_void_p),
                    ('modBaseSize', wintypes.DWORD), ('hModule', wintypes.HMODULE),
                    ('szModule', wintypes.WCHAR * 256), ('szExePath', wintypes.WCHAR * 260)]
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    kernel.CreateToolhelp32Snapshot.argtypes = [wintypes.DWORD, wintypes.DWORD]
    kernel.CreateToolhelp32Snapshot.restype = wintypes.HANDLE
    kernel.Module32FirstW.argtypes = [wintypes.HANDLE, ctypes.POINTER(ModuleEntry)]
    kernel.Module32FirstW.restype = wintypes.BOOL
    kernel.Module32NextW.argtypes = kernel.Module32FirstW.argtypes
    kernel.Module32NextW.restype = wintypes.BOOL
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel.CloseHandle.restype = wintypes.BOOL
    handle = kernel.CreateToolhelp32Snapshot(0x8 | 0x10, pid)
    if handle == ctypes.c_void_p(-1).value:
        raise BundleError('Cannot inspect the launched application modules.')
    try:
        entry = ModuleEntry()
        entry.dwSize = ctypes.sizeof(entry)
        if not kernel.Module32FirstW(handle, ctypes.byref(entry)):
            raise BundleError('Cannot enumerate the launched application modules.')
        result = []
        while True:
            result.append((entry.szModule, entry.szExePath))
            if not kernel.Module32NextW(handle, ctypes.byref(entry)):
                if ctypes.get_last_error() != 18:  # ERROR_NO_MORE_FILES
                    raise BundleError('Application module enumeration failed.')
                return result
    finally:
        kernel.CloseHandle(handle)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('directory', type=pathlib.Path)
    parser.add_argument('--output', type=pathlib.Path)
    args = parser.parse_args()
    try:
        report = verify_bundle(args.directory)
    except (BundleError, OSError) as error:
        raise SystemExit(str(error)) from None
    if args.output:
        args.output.write_text(json.dumps(report, indent=2) + '\n', encoding='utf-8')
    print(f'Windows x64 Release bundle verified: {len(report["nativeFiles"])} native files; '
          f'{len(report["runtimeFiles"])} application-local runtime files; no debug CRT imports.')


if __name__ == '__main__':
    main()
