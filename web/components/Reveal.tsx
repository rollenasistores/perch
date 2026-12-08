"use client";

import { useEffect } from "react";

/**
 * Fades in every `.reveal` element the first time it scrolls into view.
 * Elements are only hidden once this has run, so the page stays readable without JavaScript.
 */
export function RevealOnScroll() {
  useEffect(() => {
    const elements = [...document.querySelectorAll<HTMLElement>(".reveal")];
    const show = (element: Element) => element.classList.add("in");

    // Anything already on screen shows straight away, before the hidden state is switched on.
    const pending = elements.filter((element) => {
      const box = element.getBoundingClientRect();
      const visible = box.top < window.innerHeight && box.bottom > 0;
      if (visible) show(element);
      return !visible;
    });
    document.documentElement.classList.add("reveal-ready");

    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) {
          if (!entry.isIntersecting) continue;
          show(entry.target);
          observer.unobserve(entry.target);
        }
      },
      { threshold: 0.12 },
    );
    pending.forEach((element, index) => {
      element.style.transitionDelay = `${(index % 4) * 60}ms`;
      observer.observe(element);
    });
    return () => observer.disconnect();
  }, []);

  return null;
}
