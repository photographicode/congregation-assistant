// Press-and-hold confirm for actions that cannot be undone (deletes, sending, final approval), added 2026-12-17.
// Hold the pointer, Space or Enter until the bar fills; letting go early cancels. A plain click only shows the hint.
import React from "react";
import { Button } from "./components";
import "./hold-button.css";

const HOLD_MS = 1500;
type Props = Omit<React.ButtonHTMLAttributes<HTMLButtonElement>, "onClick"> & {
  onConfirm: () => void;
  busy?: boolean;
  variant?: "primary" | "danger" | "default";
};

export function HoldButton({ onConfirm, children, className, busy, ...props }: Props) {
  const [holding, setHolding] = React.useState(false), [hint, setHint] = React.useState(false);
  const timer = React.useRef<number | undefined>(undefined), fired = React.useRef(false);
  const stop = () => { window.clearTimeout(timer.current); timer.current = undefined; setHolding(false); };
  const start = () => {
    if (timer.current !== undefined || props.disabled || busy) return;
    fired.current = false; setHolding(true); setHint(false);
    timer.current = window.setTimeout(() => { timer.current = undefined; fired.current = true; setHolding(false); onConfirm(); }, HOLD_MS);
  };
  React.useEffect(() => () => window.clearTimeout(timer.current), []);
  const key = (e: React.KeyboardEvent) => e.key === " " || e.key === "Enter";
  return (
    <span className="ui-hold-wrap">
      <Button
        {...props}
        busy={busy}
        className={["ui-hold", holding ? "ui-holding" : "", className].filter(Boolean).join(" ")}
        aria-description="Press and hold to confirm"
        onPointerDown={(e) => { if (e.button === 0) start(); }}
        onPointerUp={stop}
        onPointerLeave={stop}
        onPointerCancel={stop}
        onKeyDown={(e) => { if (key(e)) { e.preventDefault(); if (!e.repeat) start(); } }}
        onKeyUp={(e) => { if (key(e)) { e.preventDefault(); stop(); } }}
        onBlur={stop}
        onClick={(e) => {
          // Screen readers activate with a bare click (detail 0) and cannot hold: ask instead.
          if (e.detail === 0) { if (!fired.current && window.confirm("Confirm this action?")) onConfirm(); return; }
          if (!fired.current) setHint(true);
        }}
        onContextMenu={(e) => e.preventDefault()}
      >
        <span className="ui-hold-fill" aria-hidden="true" />
        <span className="ui-hold-label">{children}</span>
      </Button>
      {hint && <small className="ui-hold-hint" role="status">{"Press and hold to confirm"}</small>}
    </span>
  );
}
