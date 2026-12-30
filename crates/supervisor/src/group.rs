//! Process groups (Unix) and Job Objects (Windows): the way a whole tree is
//! stopped. Terminating a parent does not stop its children by itself.

#[cfg(unix)]
mod imp {
    use nix::sys::signal::{killpg, Signal};
    use nix::unistd::Pid;

    #[derive(Debug, Clone, Copy)]
    pub enum Sig {
        Hangup,
        Interrupt,
        Term,
        Kill,
    }

    /// The group a process leads (it was started in a group of its own).
    #[derive(Debug, Clone, Copy)]
    pub struct Group(pub u32);

    impl Group {
        pub fn of(pid: u32) -> Self {
            Group(pid)
        }
        pub fn signal(&self, sig: Sig) {
            let signal = match sig {
                Sig::Hangup => Signal::SIGHUP,
                Sig::Interrupt => Signal::SIGINT,
                Sig::Term => Signal::SIGTERM,
                Sig::Kill => Signal::SIGKILL,
            };
            // The group may already be gone; that is the goal.
            let _ = killpg(Pid::from_raw(self.0 as i32), signal);
        }
        pub fn kill(&self) {
            self.signal(Sig::Kill)
        }
    }
}

#[cfg(windows)]
mod imp {
    use windows_sys::Win32::Foundation::{CloseHandle, HANDLE};
    use windows_sys::Win32::System::JobObjects::{
        AssignProcessToJobObject, CreateJobObjectW, JobObjectExtendedLimitInformation,
        SetInformationJobObject, TerminateJobObject, JOBOBJECT_EXTENDED_LIMIT_INFORMATION,
        JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE,
    };
    use windows_sys::Win32::System::Threading::{
        OpenProcess, PROCESS_SET_QUOTA, PROCESS_TERMINATE,
    };

    #[derive(Debug, Clone, Copy)]
    pub enum Sig {
        Interrupt,
        Hangup,
        Term,
        Kill,
    }

    /// A Job Object holding the process and everything it starts. Closing the
    /// last handle (the host exiting) kills the lot.
    #[derive(Debug, Clone, Copy)]
    pub struct Group(HANDLE);
    unsafe impl Send for Group {}
    unsafe impl Sync for Group {}

    impl Group {
        pub fn of(pid: u32) -> Self {
            unsafe {
                let job = CreateJobObjectW(std::ptr::null(), std::ptr::null());
                if job.is_null() {
                    return Group(std::ptr::null_mut());
                }
                let mut info: JOBOBJECT_EXTENDED_LIMIT_INFORMATION = std::mem::zeroed();
                info.BasicLimitInformation.LimitFlags = JOB_OBJECT_LIMIT_KILL_ON_JOB_CLOSE;
                SetInformationJobObject(
                    job,
                    JobObjectExtendedLimitInformation,
                    &info as *const _ as *const _,
                    std::mem::size_of::<JOBOBJECT_EXTENDED_LIMIT_INFORMATION>() as u32,
                );
                let process = OpenProcess(PROCESS_SET_QUOTA | PROCESS_TERMINATE, 0, pid);
                if !process.is_null() {
                    AssignProcessToJobObject(job, process);
                    CloseHandle(process);
                }
                Group(job)
            }
        }
        pub fn signal(&self, sig: Sig) {
            // Windows has no gentle signal for a console-less process: all end it.
            match sig {
                Sig::Interrupt | Sig::Hangup | Sig::Term | Sig::Kill => self.kill(),
            }
        }
        pub fn kill(&self) {
            if !self.0.is_null() {
                unsafe {
                    TerminateJobObject(self.0, 1);
                }
            }
        }
    }
}

pub use imp::{Group, Sig};
