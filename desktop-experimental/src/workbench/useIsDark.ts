import { useEffect, useState } from "react";

/** Whether the app is showing its dark theme (the root element's data-theme, kept by the app shell). */
export function useIsDark(): boolean {
  const read = () => document.documentElement.getAttribute("data-theme") === "dark";
  const [dark, setDark] = useState(read);
  useEffect(() => {
    const observer = new MutationObserver(() => setDark(read()));
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ["data-theme"] });
    return () => observer.disconnect();
  }, []);
  return dark;
}
