export function ShortcutDemo({ recording }: { caps: string[]; recording: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Shortcut demo" aria-hidden="true">
      <svg width="40" height="20" viewBox="0 0 40 20" fill="none">
        <rect x="2" y="2" width="16" height="16" rx="3" stroke={recording ? "#007aff" : "rgba(255,255,255,0.4)"} strokeWidth="1" />
        <rect x="22" y="2" width="16" height="16" rx="3" stroke={recording ? "#007aff" : "rgba(255,255,255,0.4)"} strokeWidth="1" />
      </svg>
    </div>
  );
}

export function HotCornerDemo({ corner }: { corner: string | null }) {
  const isTl = corner === "tl";
  const isTr = corner === "tr";
  const isBl = corner === "bl";
  const isBr = corner === "br";
  return (
    <div className="lib-settings-demo-box" title="Hot corner demo" aria-hidden="true">
      <svg width="36" height="22" viewBox="0 0 36 22" fill="none">
        <rect x="1" y="1" width="34" height="20" rx="3" stroke="rgba(255,255,255,0.3)" strokeWidth="1" />
        {isTl && <circle cx="5" cy="5" r="3" fill="#007aff" />}
        {isTr && <circle cx="31" cy="5" r="3" fill="#007aff" />}
        {isBl && <circle cx="5" cy="17" r="3" fill="#007aff" />}
        {isBr && <circle cx="31" cy="17" r="3" fill="#007aff" />}
      </svg>
    </div>
  );
}

export function NudgeDemo({ isOn }: { isOn: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Nudge demo" aria-hidden="true">
      <svg width="36" height="20" viewBox="0 0 36 20" fill="none">
        <rect x="2" y="2" width="32" height="16" rx="8" stroke={isOn ? "#007aff" : "rgba(255,255,255,0.3)"} strokeWidth="1" />
        <circle cx={isOn ? "26" : "10"} cy="10" r="5" fill={isOn ? "#007aff" : "rgba(255,255,255,0.4)"} />
      </svg>
    </div>
  );
}

export function DisplayDemo({ display }: { display: string }) {
  return (
    <div className="lib-settings-demo-box" title="Display demo" aria-hidden="true">
      <svg width="36" height="22" viewBox="0 0 36 22" fill="none">
        <rect x="1" y="1" width="34" height="20" rx="3" stroke="rgba(255,255,255,0.3)" strokeWidth="1" />
        {display !== "off" && <rect x="12" y="1" width="12" height="4" rx="2" fill="#007aff" />}
      </svg>
    </div>
  );
}

export function AutoHideDemo({ isOn }: { isOn: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Auto-hide demo" aria-hidden="true">
      <svg width="36" height="22" viewBox="0 0 36 22" fill="none">
        <rect x="1" y="1" width="34" height="20" rx="3" stroke="rgba(255,255,255,0.3)" strokeWidth="1" strokeDasharray={isOn ? "3 2" : undefined} />
      </svg>
    </div>
  );
}

export function LoginDemo({ isOn }: { isOn: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Login demo" aria-hidden="true">
      <svg width="24" height="24" viewBox="0 0 24 24" fill="none">
        <path d="M12 4V12M12 4C8 4 5 7 5 11C5 15 8 18 12 18C16 18 19 15 19 11C19 7 16 4 12 4Z" stroke={isOn ? "#007aff" : "rgba(255,255,255,0.4)"} strokeWidth="1.5" strokeLinecap="round" />
      </svg>
    </div>
  );
}

export function DockDemo({ isOn }: { isOn: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Taskbar demo" aria-hidden="true">
      <svg width="36" height="22" viewBox="0 0 36 22" fill="none">
        <rect x="1" y="1" width="34" height="20" rx="3" stroke="rgba(255,255,255,0.3)" strokeWidth="1" />
        <rect x="1" y="17" width="34" height="4" fill="rgba(255,255,255,0.1)" />
        {isOn && <circle cx="8" cy="19" r="1.5" fill="#007aff" />}
      </svg>
    </div>
  );
}

export function ScreenRecordingDemo({ allowed }: { allowed: boolean }) {
  return (
    <div className="lib-settings-demo-box" title="Screen recording demo" aria-hidden="true">
      <svg width="24" height="24" viewBox="0 0 24 24" fill="none">
        <circle cx="12" cy="12" r="8" stroke={allowed ? "#30d158" : "rgba(255,255,255,0.3)"} strokeWidth="1.5" />
        <circle cx="12" cy="12" r="4" fill={allowed ? "#30d158" : "rgba(255,255,255,0.3)"} />
      </svg>
    </div>
  );
}
