import React, { useEffect, useRef } from "react";

const FOCUSABLE = "a[href], button:not(:disabled), input:not(:disabled), select:not(:disabled), textarea:not(:disabled)";

/** A dialog that keeps the keyboard inside it, closes with Escape, and returns to where the user was. */
export default function Modal({ label, className = "modal card", onClose, children }) {
    const boxRef = useRef(null);
    const closeRef = useRef(onClose);
    closeRef.current = onClose;

    useEffect(() => {
        const previous = document.activeElement;
        const box = boxRef.current;
        (box.querySelector("[data-autofocus]") || box.querySelector("input, select, textarea") || box.querySelector(FOCUSABLE) || box).focus();

        function onKeyDown(e) {
            const dialogs = document.querySelectorAll("[role=dialog]");
            if (dialogs[dialogs.length - 1] !== box) return; // Another dialog is open above this one
            if (e.key === "Escape") closeRef.current();
            if (e.key !== "Tab") return;
            const items = [...box.querySelectorAll(FOCUSABLE)];
            const edge = e.shiftKey ? items[0] : items[items.length - 1];
            if (items.length > 0 && document.activeElement === edge) {
                e.preventDefault();
                (e.shiftKey ? items[items.length - 1] : items[0]).focus();
            }
        }
        document.addEventListener("keydown", onKeyDown);
        return () => {
            document.removeEventListener("keydown", onKeyDown);
            previous?.focus?.();
        };
    }, []);

    return (
        <div className="modal-backdrop" onMouseDown={(e) => { if (e.target === e.currentTarget) onClose(); }}>
            <div ref={boxRef} className={className} role="dialog" aria-modal="true" aria-label={label} tabIndex={-1}>
                {children}
            </div>
        </div>
    );
}
