"""Run a rendered Windows test on a private, non-interactive desktop."""
import ctypes as ct
from ctypes import wintypes as wt
import msvcrt
import os
import subprocess
import sys
import tempfile
import uuid
import _winapi


class JobLimits(ct.Structure):
    # JOBOBJECT_EXTENDED_LIMIT_INFORMATION. Only LimitFlags is set.
    _fields_ = [
        ("time_limits", ct.c_int64 * 2), ("flags", wt.DWORD), ("working_set", ct.c_size_t * 2),
        ("process_count", wt.DWORD), ("affinity", ct.c_size_t), ("priority", wt.DWORD),
        ("scheduling", wt.DWORD), ("io_counters", ct.c_uint64 * 6), ("memory", ct.c_size_t * 4),
    ]


class StartupInfo(ct.Structure):
    _fields_ = [
        ("cb", wt.DWORD), ("reserved", wt.LPWSTR), ("desktop", wt.LPWSTR), ("title", wt.LPWSTR),
        ("geometry", wt.DWORD * 7), ("flags", wt.DWORD), ("show", wt.WORD),
        ("reserved_size", wt.WORD), ("reserved_data", wt.LPVOID),
        ("stdin", wt.HANDLE), ("stdout", wt.HANDLE), ("stderr", wt.HANDLE),
    ]


class ProcessInfo(ct.Structure):
    _fields_ = [("process", wt.HANDLE), ("thread", wt.HANDLE), ("pid", wt.DWORD), ("tid", wt.DWORD)]


def run(command):
    if not command:
        sys.exit("Usage: python tools/background.py EXECUTABLE [ARGS...]")
    # subprocess.STARTUPINFO doesn't expose lpDesktop. Set it before Godot creates
    # its first window so even the splash screen cannot take keyboard focus.
    user = ct.WinDLL("user32", use_last_error=True)
    kernel = ct.WinDLL("kernel32", use_last_error=True)
    user.CreateDesktopW.restype = wt.HANDLE
    user.CloseDesktop.argtypes = [wt.HANDLE]
    name = "Dorbit-" + uuid.uuid4().hex
    desktop = user.CreateDesktopW(name, None, None, 0, 0x0002, None)  # DESKTOP_CREATEWINDOW
    if not desktop:
        raise ct.WinError(ct.get_last_error())
    try:
        return launch(kernel, name, command)
    finally:
        user.CloseDesktop(desktop)


def launch(kernel, name, command):
    # Keep the console launcher and its GUI child together. Closing this job on
    # timeout or interruption also stops the otherwise inaccessible game.
    kernel.CreateJobObjectW.restype = wt.HANDLE
    kernel.SetInformationJobObject.argtypes = [wt.HANDLE, wt.INT, wt.LPVOID, wt.DWORD]
    kernel.AssignProcessToJobObject.argtypes = [wt.HANDLE, wt.HANDLE]
    kernel.ResumeThread.argtypes = [wt.HANDLE]
    job = kernel.CreateJobObjectW(None, None)
    if not job:
        raise ct.WinError(ct.get_last_error())
    try:
        limits = JobLimits(flags=0x2000)  # JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE
        if not kernel.SetInformationJobObject(job, 9, ct.byref(limits), ct.sizeof(limits)):
            raise ct.WinError(ct.get_last_error())
        info = StartupInfo(cb=ct.sizeof(StartupInfo), desktop=name, flags=subprocess.STARTF_USESTDHANDLES)
        proc = ProcessInfo()
        with open(os.devnull, "rb") as null:
            handles = [msvcrt.get_osfhandle(stream.fileno()) for stream in (null, sys.stdout, sys.stderr)]
            info.stdin, info.stdout, info.stderr = handles
            inherited = [os.get_handle_inheritable(h) for h in handles]
            try:
                for handle in handles:
                    os.set_handle_inheritable(handle, True)
                line = ct.create_unicode_buffer(subprocess.list2cmdline(command))
                flags = subprocess.CREATE_NO_WINDOW | 0x0004  # CREATE_SUSPENDED
                if not kernel.CreateProcessW(None, line, None, None, True, flags,
                                             None, None, ct.byref(info), ct.byref(proc)):
                    raise ct.WinError(ct.get_last_error())
            finally:
                for handle, previous in zip(handles, inherited):
                    os.set_handle_inheritable(handle, previous)
        try:
            if not kernel.AssignProcessToJobObject(job, proc.process):
                error = ct.WinError(ct.get_last_error())
                _winapi.TerminateProcess(proc.process, 1)
                raise error
            if kernel.ResumeThread(proc.thread) == -1:
                raise ct.WinError(ct.get_last_error())
            while _winapi.WaitForSingleObject(proc.process, 200) == _winapi.WAIT_TIMEOUT:
                pass
            return _winapi.GetExitCodeProcess(proc.process)
        finally:
            _winapi.CloseHandle(proc.thread)
            _winapi.CloseHandle(proc.process)
    finally:
        _winapi.CloseHandle(job)


if __name__ == "__main__":
    if sys.argv[1:2] == ["--temporary-profile"]:
        with tempfile.TemporaryDirectory(prefix="dorbit-render-") as profile:
            os.environ.update(APPDATA=profile, XDG_DATA_HOME=profile, DORBIT_TEST_PROFILE="isolated")
            sys.exit(run(sys.argv[2:]))
    sys.exit(run(sys.argv[1:]))
