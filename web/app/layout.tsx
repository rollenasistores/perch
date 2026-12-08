import type { Metadata, Viewport } from "next";
import "./globals.css";

export const metadata: Metadata = {
  title: "Perch — put your Mac's notch to work",
  description:
    "Perch turns the MacBook notch into a place for your music, timers, files, clipboard and Claude Code. Native, private, and out of the way until you need it.",
  openGraph: {
    title: "Perch — put your Mac's notch to work",
    description: "Music, timers, files, clipboard and Claude Code, living in the notch.",
    type: "website",
  },
};

export const viewport: Viewport = {
  themeColor: "#0b0b10",
};

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
