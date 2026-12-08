const paths = {
  home: "M12 3l9 8h-2.500v9h-5v-6h-3v6h-5v-9H3z",
  tray: "M5 5h14l3 8v6H2v-6zm1.400 2l-2.200 6H9a3 3 0 006 0h4.800L17.600 7z",
  clip: "M8 2h10a2 2 0 012 2v12h-2V4H8zM4 6h10a2 2 0 012 2v12a2 2 0 01-2 2H4a2 2 0 01-2-2V8a2 2 0 012-2z",
  chart: "M3 12h4.500v8H3zm6.750-4h4.500v12h-4.500zM16.500 5H21v15h-4.500z",
  gear: "M12 8a4 4 0 100 8 4 4 0 000-8zm9 5.200v-2.400l-2.300-.500a7 7 0 00-.700-1.700l1.300-2-1.700-1.700-2 1.300a7 7 0 00-1.700-.700L13.200 3h-2.400l-.500 2.300a7 7 0 00-1.700.700l-2-1.300-1.700 1.700 1.300 2a7 7 0 00-.700 1.700L3 10.800v2.400l2.300.500c.200.600.400 1.200.700 1.700l-1.300 2 1.700 1.700 2-1.300c.500.300 1.100.500 1.700.700l.500 2.300h2.400l.500-2.300a7 7 0 001.700-.700l2 1.300 1.700-1.700-1.300-2c.300-.500.500-1.100.700-1.700z",
  play: "M7 4l13 8-13 8z",
  pause: "M6 4h4v16H6zm8 0h4v16h-4z",
  prev: "M11 12l10-7v14zM3 12l10-7v14z",
  next: "M13 12L3 5v14zm8 0L11 5v14z",
} as const;

export type IconName = keyof typeof paths;

/** A small filled glyph used inside the notch demo. */
export function Icon({ name }: { name: IconName }) {
  return (
    <svg viewBox="0 0 24 24" aria-hidden="true">
      <path d={paths[name]} />
    </svg>
  );
}
