"use client";

import { useState } from "react";

const THEMES = [
  { name: "Sunset", a: "#ffb84d", b: "#ff6b6b" },
  { name: "Ocean", a: "#66d9ff", b: "#5c80ff" },
  { name: "Mint", a: "#8cf2a6", b: "#33ccbf" },
  { name: "Mono", a: "#ffffff", b: "#b3b3b3" },
];

/** Recolours the whole page, the way the accent setting does in the app. */
export function ThemePicker() {
  const [active, setActive] = useState("Sunset");

  return (
    <div className="themes">
      {THEMES.map((theme) => (
        <button
          key={theme.name}
          className={active === theme.name ? "on" : ""}
          onClick={() => {
            setActive(theme.name);
            const root = document.documentElement.style;
            root.setProperty("--warm-a", theme.a);
            root.setProperty("--warm-b", theme.b);
          }}
        >
          <i style={{ background: `linear-gradient(135deg, ${theme.a}, ${theme.b})` }} />
          {theme.name}
        </button>
      ))}
    </div>
  );
}
