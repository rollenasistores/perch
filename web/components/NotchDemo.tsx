"use client";

import { useEffect, useRef, useState } from "react";
import { Icon, type IconName } from "./Icon";

type Tab = "home" | "files" | "clips" | "usage";
type Peek =
  | { kind: "volume"; value: number }
  | { kind: "track" }
  | { kind: "charge" };

const TABS: { id: Tab; icon: IconName; label: string }[] = [
  { id: "home", icon: "home", label: "Home" },
  { id: "files", icon: "tray", label: "File shelf" },
  { id: "clips", icon: "clip", label: "Clipboard" },
  { id: "usage", icon: "chart", label: "AI usage" },
];

const TRACK_LENGTH = 218;
const WEEK = [
  ["T", 34], ["F", 58], ["S", 12], ["S", 8], ["M", 72], ["T", 100], ["W", 46],
] as const;

const clock = (seconds: number) =>
  `${Math.floor(seconds / 60)}:${String(Math.floor(seconds % 60)).padStart(2, "0")}`;

function Equalizer({ paused }: { paused: boolean }) {
  return (
    <div className="eq">
      {[0, 1, 2, 3].map((i) => (
        <i key={i} style={{ animationPlayState: paused ? "paused" : "running" }} />
      ))}
    </div>
  );
}

/** A working model of the app's notch: hover to open, switch tabs, trigger the pop-outs. */
export function NotchDemo() {
  const [open, setOpen] = useState(false);
  const [asking, setAsking] = useState(false);
  const [tab, setTab] = useState<Tab>("home");
  const [peek, setPeek] = useState<Peek | null>(null);
  const [used, setUsed] = useState(false);
  const [playing, setPlaying] = useState(true);
  const [position, setPosition] = useState(84);
  const [timer, setTimer] = useState({ remaining: 0, total: 0 });
  const [time, setTime] = useState("9:41 AM");

  const notch = useRef<HTMLDivElement>(null);
  const closeTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const peekTimer = useRef<ReturnType<typeof setTimeout>>(undefined);
  const isOpen = useRef(false);

  useEffect(() => {
    isOpen.current = open;
  }, [open]);

  // One tick a second drives the progress bar, the demo timer (a minute per second) and the clock.
  useEffect(() => {
    const tick = () => {
      setTime(new Date().toLocaleTimeString([], { hour: "numeric", minute: "2-digit" }));
      setPosition((p) => (playing ? (p + 1) % TRACK_LENGTH : p));
      setTimer((t) => (t.remaining > 0 ? { ...t, remaining: Math.max(0, t.remaining - 60) } : t));
    };
    const id = setInterval(tick, 1000);
    return () => clearInterval(id);
  }, [playing]);

  // A first pop-out so the idea lands before anyone hovers.
  useEffect(() => {
    const id = setTimeout(() => showPeek({ kind: "track" }, false), 1400);
    return () => clearTimeout(id);
  }, []);

  // Clicking anywhere else closes the notch, unless a permission request is waiting.
  useEffect(() => {
    const onDown = (event: PointerEvent) => {
      const target = event.target as Element;
      if (notch.current?.contains(target) || target.closest(".triggers")) return;
      setOpen(false);
      setAsking(false);
    };
    document.addEventListener("pointerdown", onDown);
    return () => document.removeEventListener("pointerdown", onDown);
  }, []);

  function openNotch() {
    clearTimeout(closeTimer.current);
    clearTimeout(peekTimer.current);
    setPeek(null);
    setOpen(true);
    setUsed(true);
  }

  function leaveNotch() {
    if (asking) return;
    closeTimer.current = setTimeout(() => setOpen(false), 280);
  }

  function showPeek(next: Peek, markUsed = true) {
    if (!markUsed && isOpen.current) return; // never interrupt someone already exploring
    if (markUsed) setUsed(true);
    setAsking(false);
    setOpen(false);
    setPeek(next);
    clearTimeout(peekTimer.current);
    peekTimer.current = setTimeout(() => setPeek(null), 2200);
  }

  function ask() {
    setUsed(true);
    setAsking(true);
    openNotch();
  }

  function answer(event: React.MouseEvent) {
    event.stopPropagation(); // the notch itself opens on click, so keep this one from reaching it
    setAsking(false);
    setOpen(false);
  }

  const timing = timer.remaining > 0;
  const live = timing || playing;
  const state = open ? "open" : peek ? "peek" : "";

  return (
    <div className="stage">
      <div className={`screen${used ? " used" : ""}`}>
        <div className="menubar">
          <span><b>Finder</b></span><span>File</span><span>Edit</span><span>View</span><span>Go</span>
          <span className="right"><span>100%</span><span suppressHydrationWarning>{time}</span></span>
        </div>
        <div className="hint">
          <svg width="22" height="22" viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="2.200" strokeLinecap="round" strokeLinejoin="round">
            <path d="M12 19V5M5 12l7-7 7 7" />
          </svg>
          Hover the notch. It&apos;s a working demo.
        </div>

        <div
          ref={notch}
          className={`notch ${live ? "live" : ""} ${state}`}
          role="group"
          aria-label="Interactive Perch demo"
          onPointerEnter={openNotch}
          onPointerLeave={leaveNotch}
          onClick={openNotch}
        >
          <div className="ears">
            <div className="art" style={{ visibility: playing ? "visible" : "hidden" }} />
            {timing ? <span className="earTime">{clock(timer.remaining)}</span> : playing ? <Equalizer paused={false} /> : <span />}
          </div>

          <div className="peekRow">
            {peek?.kind === "volume" && (
              <>
                <span>🔊</span>
                <div className="bar"><b style={{ width: `${peek.value}%` }} /></div>
                <span style={{ width: 26, textAlign: "right" }}>{peek.value}</span>
              </>
            )}
            {peek?.kind === "track" && (
              <>
                <span style={{ color: "#ff9a76" }}>♪</span>
                <span>Golden Hour Drive</span>
                <small>The Perch Demo Band</small>
              </>
            )}
            {peek?.kind === "charge" && (
              <>
                <span style={{ color: "#5ce680" }}>⚡</span>
                <span>Charging</span>
                <small>82%</small>
              </>
            )}
          </div>

          <div className="openBody">
            <div className="tabs">
              {TABS.map((t) => (
                <button
                  key={t.id}
                  className={!asking && tab === t.id ? "on" : ""}
                  aria-label={t.label}
                  onClick={() => { setAsking(false); setTab(t.id); }}
                >
                  <Icon name={t.icon} />
                </button>
              ))}
              <span className="gear"><Icon name="gear" /></span>
            </div>

            {asking ? (
              <div className="panel ask on">
                <div className="card">
                  <div className="head">
                    <span className="label">Claude Code wants permission</span>
                    <span className="dim">my-project</span>
                  </div>
                  <div className="cmd">
                    <span className="tool">Bash</span>
                    <span>npm run build &amp;&amp; git push origin main</span>
                  </div>
                  <div className="acts">
                    <button className="term" onClick={answer}>Answer in terminal</button>
                    <button className="no" onClick={answer}>Deny</button>
                    <button className="yes" onClick={answer}>Allow</button>
                  </div>
                </div>
              </div>
            ) : tab === "home" ? (
              <div className="panel on" key="home">
                <div className="card np">
                  <div className="art" />
                  <div className="meta">
                    <div className="src"><span>SPOTIFY</span><Equalizer paused={!playing} /></div>
                    <h4>Golden Hour Drive</h4>
                    <p>The Perch Demo Band</p>
                    <div className="bar"><b style={{ width: `${(position / TRACK_LENGTH) * 100}%` }} /></div>
                    <div className="times"><span>{clock(position)}</span><span>{clock(TRACK_LENGTH)}</span></div>
                    <div className="ctrl">
                      <button aria-label="Previous" onClick={() => setPosition(0)}><Icon name="prev" /></button>
                      <button className="play" aria-label={playing ? "Pause" : "Play"} onClick={() => setPlaying((p) => !p)}>
                        <Icon name={playing ? "pause" : "play"} />
                      </button>
                      <button aria-label="Next" onClick={() => setPosition(0)}><Icon name="next" /></button>
                    </div>
                  </div>
                </div>
                <div className={`card timer${timing ? " running" : ""}`}>
                  <div className="label">Timer</div>
                  <div className="chips">
                    {[5, 15, 25, 50].map((minutes) => (
                      <button key={minutes} className="chip" onClick={() => setTimer({ remaining: minutes * 60, total: minutes * 60 })}>
                        {minutes} <span>min</span>
                      </button>
                    ))}
                    <button className="chip pomo" onClick={() => setTimer({ remaining: 1500, total: 1500 })}>
                      Pomodoro <span>25 / 5</span>
                    </button>
                  </div>
                  <div className="ring">
                    <div className="wrapd">
                      <div className="dial" style={{ "--p": timer.total ? timer.remaining / timer.total : 0 } as React.CSSProperties} />
                      <time>{clock(timer.remaining)}</time>
                    </div>
                    <button onClick={() => setTimer({ remaining: 0, total: 0 })}>Stop</button>
                  </div>
                </div>
              </div>
            ) : tab === "files" ? (
              <div className="panel files on" key="files">
                <div className="file"><i style={{ background: "linear-gradient(#ff7a7a,#d93b3b)" }}>PDF</i>invoice-march.pdf</div>
                <div className="file"><i style={{ background: "linear-gradient(#6fb1ff,#3a6fe0)" }}>PNG</i>hero-shot.png</div>
                <div className="file"><i style={{ background: "linear-gradient(#6fe0a4,#249a63)" }}>CSV</i>signups.csv</div>
                <div className="drop">Drop files on the notch to park them. Drag them out where you need them.</div>
              </div>
            ) : tab === "clips" ? (
              <div className="panel clips on" key="clips">
                <div className="search">Search copies</div>
                <div className="clip"><i /><span>Thanks! Sending the revised quote this afternoon.</span><small>9:38</small></div>
                <div className="clip link"><i /><span>https://example.com/docs/getting-started</span><small>9:31</small></div>
                <div className="clip pin"><i /><span>The address you paste every single week</span><small>pinned</small></div>
                <div className="clip"><i /><span>git rebase -i HEAD~3</span><small>9:12</small></div>
                <div className="clip"><i /><span>#ff6b6b</span><small>8:57</small></div>
              </div>
            ) : (
              <div className="panel usage on" key="usage">
                <div className="card">
                  <div className="label">Claude Code · today</div>
                  <div className="big grad">48.2M</div>
                  <div className="dim">226 responses</div>
                  <div className="rows">
                    <div><span>Input</span><b>474</b></div>
                    <div><span>Output</span><b>420.3K</b></div>
                    <div><span>Cache write</span><b>907.9K</b></div>
                    <div><span>Cache read</span><b>46.9M</b></div>
                  </div>
                </div>
                <div className="card">
                  <div className="label">5-hour session</div>
                  <div className="big coolText">62%</div>
                  <div className="dim">31M of 50M · resets in 1h 32m</div>
                  <div className="bar"><b /></div>
                </div>
                <div className="card">
                  <div className="label">Last 7 days</div>
                  <div className="week">
                    {WEEK.map(([day, height], i) => (
                      <div key={i}><b style={{ height: `${height}%`, animationDelay: `${i * 0.04}s` }} />{day}</div>
                    ))}
                  </div>
                </div>
              </div>
            )}
          </div>
        </div>
      </div>

      <div className="triggers">
        <span>Try a moment:</span>
        <button onClick={() => showPeek({ kind: "volume", value: 30 + Math.round(Math.random() * 60) })}>Volume key</button>
        <button onClick={() => showPeek({ kind: "track" })}>New track</button>
        <button onClick={() => showPeek({ kind: "charge" })}>Plug in</button>
        <button onClick={ask}>Claude asks</button>
      </div>
    </div>
  );
}
