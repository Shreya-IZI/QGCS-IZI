import React, { useEffect, useRef, useState } from "react";

const MENU_WIDTH = 230;
const ITEM_HEIGHT = 40;

/** The less common actions of a table row. Items are { label, onSelect, danger, disabled, hint } or empty. */
export default function ActionMenu({ label, items }) {
    const [position, setPosition] = useState(null);
    const buttonRef = useRef(null);
    const menuRef = useRef(null);
    const shown = items.filter(Boolean);

    function open() {
        const button = buttonRef.current.getBoundingClientRect();
        const height = shown.length * ITEM_HEIGHT + 12;
        const fitsBelow = button.bottom + height < window.innerHeight;
        setPosition({
            left: Math.max(8, button.right - MENU_WIDTH),
            top: fitsBelow ? button.bottom + 4 : Math.max(8, button.top - height - 4),
        });
    }

    useEffect(() => {
        if (!position) return undefined;
        menuRef.current.querySelector("button:not(:disabled)")?.focus();
        const close = () => setPosition(null);
        const onPointerDown = (e) => {
            if (!menuRef.current.contains(e.target) && !buttonRef.current.contains(e.target)) close();
        };
        const onKey = (e) => {
            if (e.key !== "Escape" && e.key !== "Tab") return;
            close();
            buttonRef.current.focus();
        };
        document.addEventListener("pointerdown", onPointerDown);
        document.addEventListener("keydown", onKey);
        window.addEventListener("scroll", close, true);
        window.addEventListener("resize", close);
        return () => {
            document.removeEventListener("pointerdown", onPointerDown);
            document.removeEventListener("keydown", onKey);
            window.removeEventListener("scroll", close, true);
            window.removeEventListener("resize", close);
        };
    }, [position]);

    function onKeyDown(e) {
        if (e.key !== "ArrowDown" && e.key !== "ArrowUp") return;
        e.preventDefault();
        const buttons = [...menuRef.current.querySelectorAll("button:not(:disabled)")];
        const step = e.key === "ArrowDown" ? 1 : -1;
        buttons[(buttons.indexOf(document.activeElement) + step + buttons.length) % buttons.length]?.focus();
    }

    return (
        <>
            <button
                ref={buttonRef}
                className="button button-ghost button-sm more-button"
                type="button"
                aria-label={`More actions for ${label}`}
                title="More actions"
                aria-haspopup="menu"
                aria-expanded={Boolean(position)}
                onClick={() => (position ? setPosition(null) : open())}
            >
                ⋯
            </button>
            {position && (
                <div ref={menuRef} className="action-menu" role="menu" style={{ ...position, width: MENU_WIDTH }} onKeyDown={onKeyDown}>
                    {shown.map((item) => (
                        <button
                            key={item.label}
                            type="button"
                            role="menuitem"
                            className={item.danger ? "is-danger" : ""}
                            disabled={item.disabled}
                            title={item.hint}
                            onClick={() => {
                                setPosition(null);
                                buttonRef.current.focus();
                                item.onSelect();
                            }}
                        >
                            {item.label}
                        </button>
                    ))}
                </div>
            )}
        </>
    );
}
