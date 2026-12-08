import Image from "next/image";
import { NotchDemo } from "@/components/NotchDemo";
import { RevealOnScroll } from "@/components/Reveal";
import { ThemePicker } from "@/components/ThemePicker";

// TODO: point this at the real download once there is a signed build to ship.
const DOWNLOAD_URL = "#get";

const FEATURES: { title: string; body: string; wide?: boolean; icon: React.ReactNode }[] = [
  {
    title: "Now Playing",
    wide: true,
    body: "Spotify and Apple Music with artwork, progress and play, pause and skip. The player takes its colour from the album cover, and a tiny equaliser sits beside the notch while music plays.",
    icon: <><path d="M9 18V5l12-2v13" /><circle cx="6" cy="18" r="3" /><circle cx="18" cy="16" r="3" /></>,
  },
  {
    title: "Timer & Pomodoro",
    wide: true,
    body: "Start 5, 15, 25 or 50 minutes in one click, or loop 25 minutes of focus with 5 of rest. The countdown stays visible beside the notch, and it chimes when time is up.",
    icon: <><circle cx="12" cy="13" r="8" /><path d="M12 9v4l2.500 2M9 2h6" /></>,
  },
  {
    title: "File shelf",
    body: "Drag anything onto the notch to park it. Drag it back out into any app, or peek at it with Quick Look.",
    icon: <><path d="M22 12h-6l-2 3h-4l-2-3H2" /><path d="M5.500 5h13L22 12v6a2 2 0 01-2 2H4a2 2 0 01-2-2v-6z" /></>,
  },
  {
    title: "Clipboard history",
    body: "Your recent text, links and images. Search them, pin the ones you paste every week, click to copy again.",
    icon: <><rect x="8" y="2" width="8" height="4" rx="1" /><path d="M16 4h2a2 2 0 012 2v14a2 2 0 01-2 2H6a2 2 0 01-2-2V6a2 2 0 012-2h2" /></>,
  },
  {
    title: "Volume & brightness",
    body: "A slim bar under the notch instead of the system overlay, so it never covers what you're watching.",
    icon: <path d="M11 5L6 9H2v6h4l5 4zM15.500 8.500a5 5 0 010 7M19 5a10 10 0 010 14" />,
  },
  {
    title: "Live moments",
    body: "The notch pops out for a second when a new track starts, when you plug in, or when your headphones connect.",
    icon: <path d="M13 2L3 14h9l-1 8 10-12h-9z" />,
  },
  {
    title: "Temperature & system",
    body: "CPU and GPU temperature, load on every core, memory, fan speed, power draw and battery health. The notch warns you when the chip runs hot.",
    icon: <path d="M14 14.760V3.500a2.500 2.500 0 00-5 0v11.260a4.500 4.500 0 105 0z" />,
  },
  {
    title: "Next meeting",
    body: "Your next calendar event with a countdown, right above the timer. It turns warm when you have ten minutes left.",
    icon: <><rect x="3" y="4" width="18" height="18" rx="2" /><path d="M16 2v4M8 2v4M3 10h18" /></>,
  },
];

const FAQ = [
  ["Which Macs does it work on?", "Perch needs macOS 14 Sonoma or later. It is designed around the notch on recent MacBook Pro and MacBook Air models."],
  ["Which music apps are supported?", "Spotify and Apple Music. The first time one of them plays, macOS asks whether Perch may control it; that is what lets it show the track and send play, pause and skip."],
  ["Why does it ask for Accessibility access?", "Only if you choose to replace the system volume and brightness overlay. Perch then handles those keys itself so the system overlay never appears. Leave the option off and no access is needed."],
  ["How do Claude Code approvals work?", "Turning the option on adds a permission hook to your Claude Code settings, with a backup saved beside it. New sessions send their permission prompts to the notch. Turning it off removes the hook again."],
  ["How does it know what my sessions are doing?", "It reads the transcripts Claude Code already saves on your Mac. That shows whether Claude is working or has finished its turn; it cannot show whether the terminal window is still open."],
  ["What does asking a question from the notch cost?", "It goes through the Claude Code command-line tool on your Mac, so it counts toward the same usage as any Claude Code session. It runs with no tools and is not saved as a session."],
  ["Are the dollar figures my bill?", "No. They are what the tokens would cost at API list prices. A Claude subscription is not billed per token."],
  ["Does the usage tab show my plan's limit?", "No. The local logs contain what you used, not what your plan allows. You can set your own session budget and Perch will track against that."],
  ["Does it slow my Mac down?", "Perch is a small native app that idles at close to zero CPU. It only animates while the notch is open or music is playing."],
];

export default function Home() {
  return (
    <>
      <RevealOnScroll />

      <nav>
        <div className="wrap">
          <a className="brand" href="#top">
            <Image src="/icon.png" alt="" width={30} height={30} priority />
            Perch
          </a>
          <div className="links">
            <a href="#features">Features</a>
            <a href="#claude">Claude Code</a>
            <a href="#privacy">Privacy</a>
            <a href="#faq">FAQ</a>
          </div>
          <a className="btn primary small" href="#get">Get Perch</a>
        </div>
      </nav>

      <header className="hero" id="top">
        <div className="wrap">
          <span className="pill"><i /> For MacBooks with a notch · macOS 14 or later</span>
          <h1>The notch finally <span className="grad">does something.</span></h1>
          <p className="lead">
            Perch turns that black cut-out into the handiest spot on your Mac: your music, a focus timer,
            a shelf for files, your clipboard, and Claude Code, all one hover away.
          </p>
          <div className="cta">
            <a className="btn primary" href="#get">Get Perch for Mac</a>
            <a className="btn ghost" href="#features">See what it does</a>
          </div>
          <p className="fine">Native Swift app. No account. Nothing leaves your Mac.</p>
          <NotchDemo />
        </div>
      </header>

      <section id="features">
        <div className="wrap">
          <div className="eyebrow grad reveal">Everything in one place</div>
          <h2 className="reveal">Small things you do all day, moved to where your eyes already are.</h2>
          <p className="sub reveal">
            Perch stays the size of the notch until something happens or you reach for it. Then it opens
            with exactly what you need.
          </p>

          <div className="grid">
            {FEATURES.map((feature) => (
              <div key={feature.title} className={`tile reveal${feature.wide ? " wide" : ""}`}>
                <div className="ico"><svg viewBox="0 0 24 24" aria-hidden="true">{feature.icon}</svg></div>
                <h3>{feature.title}</h3>
                <p>{feature.body}</p>
              </div>
            ))}
            <div className="tile reveal">
              <div className="ico">
                <svg viewBox="0 0 24 24" aria-hidden="true">
                  <circle cx="12" cy="12" r="3" />
                  <path d="M12 2v3M12 19v3M2 12h3M19 12h3M5 5l2 2M17 17l2 2M19 5l-2 2M7 17l-2 2" />
                </svg>
              </div>
              <h3>Make it yours</h3>
              <p>Four accent themes, three sizes, hover or click to open, and a switch for every tab and alert. Try one:</p>
              <ThemePicker />
            </div>
          </div>
        </div>
      </section>

      <section id="claude">
        <div className="wrap split">
          <div>
            <div className="eyebrow grad reveal">Built for Claude Code</div>
            <h2 className="reveal">Approve your agent without leaving what you&apos;re doing.</h2>
            <p className="sub reveal">
              Every Claude Code session on your Mac, in one place: which are working, which are waiting for you,
              and which just finished. When one needs permission, the notch opens with the exact command or the
              exact lines it wants to change.
            </p>
            <ul className="checks reveal">
              <li><span><b>All your sessions at a glance.</b> Working, needs you, or done, with the project&apos;s branch, pull-request checks and running dev server beside them. The notch pops out when a long task finishes.</span></li>
              <li><span><b>Allow, deny, or always allow.</b> File edits show the lines removed and added before you say yes. &ldquo;Always&rdquo; remembers one exact command and nothing wider.</span></li>
              <li><span><b>Ask a quick question.</b> Type it in the notch and read the answer there, through the Claude Code sign-in you already have.</span></li>
              <li><span><b>Never in the way.</b> If Perch is closed or you don&apos;t answer within a minute, the normal terminal prompt appears.</span></li>
              <li><span><b>See your usage at a glance.</b> Tokens today, your current 5-hour session and the last seven days, with what they would cost at API list prices, read from Claude Code&apos;s local logs.</span></li>
              <li><span><b>Set your own budget.</b> Perch shows the percentage used and warns you at 80% and 95%.</span></li>
            </ul>
          </div>
          <div className="term reveal">
            <header><i /><i /><i /></header>
            <pre>
              <span className="c"># Claude Code is about to run something</span>{"\n"}
              <span className="w">●</span>{" Bash(npm run build && git push origin main)\n\n"}
              <span className="c"># The notch opens. You click Allow.</span>{"\n"}
              <span className="g">✓</span>{" Allowed from Perch\n\n"}
              {"  ▸ vite build        "}<span className="g">done</span>{" in 4.2s\n"}
              {"  ▸ git push          "}<span className="g">main → origin/main</span>{"\n\n"}
              <span className="c"># You never switched windows.</span>
            </pre>
          </div>
        </div>
      </section>

      <section id="privacy">
        <div className="wrap">
          <div className="eyebrow grad reveal">Private by design</div>
          <h2 className="reveal">It runs on your Mac and stays there.</h2>
          <p className="sub reveal">
            Perch has no account, no server and no analytics. Each permission is asked for only when you
            turn on the feature that needs it.
          </p>
          <div className="private">
            <div className="reveal">
              <h3>Clipboard stays in memory</h3>
              <p>Copies are never written to disk and are gone when Perch quits. Anything a password manager marks as private is skipped.</p>
            </div>
            <div className="reveal">
              <h3>Usage comes from local logs</h3>
              <p>Token counts are read from the files Claude Code already keeps on your Mac. No API key, no sign-in.</p>
            </div>
            <div className="reveal">
              <h3>Permissions are opt-in</h3>
              <p>Music control, calendar and the volume keys each ask separately, and every one of them can stay off.</p>
            </div>
          </div>
        </div>
      </section>

      <section id="faq">
        <div className="wrap">
          <div className="eyebrow grad reveal">Questions</div>
          <h2 className="reveal">Good to know.</h2>
          <div className="faq">
            {FAQ.map(([question, answer]) => (
              <details key={question} className="reveal">
                <summary>{question}</summary>
                <p>{answer}</p>
              </details>
            ))}
          </div>
        </div>
      </section>

      <section className="final" id="get">
        <div className="wrap">
          <Image className="reveal" src="/icon.png" alt="Perch app icon" width={112} height={112} />
          <h2 className="reveal">Give your notch a job.</h2>
          <p className="sub center reveal">Download Perch, hover the notch, and it&apos;s already working.</p>
          <div className="cta spaced reveal">
            <a className="btn primary" href={DOWNLOAD_URL}>Download for macOS</a>
          </div>
          <p className="fine reveal">macOS 14 or later</p>
        </div>
      </section>

      <footer>
        <div className="wrap">
          <span>© Perch</span>
          <span>Spotify, Apple Music, macOS and Claude are trademarks of their owners. Perch is not affiliated with them.</span>
        </div>
      </footer>
    </>
  );
}
