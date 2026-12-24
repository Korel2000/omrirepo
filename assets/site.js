(() => {
  const root = document.documentElement;
  const save = (k, v) => { try { localStorage.setItem(k, v); } catch {} };
  const search = document.getElementById("q");
  const lang = value => {
    root.dataset.lang = root.lang = value;
    root.dir = value === "he" ? "rtl" : "ltr";
    if (search) search.placeholder = search.getAttribute("aria-label") ? search.dataset[value] : "";
    if (search) search.setAttribute("aria-label", search.dataset[value]);
  };
  lang(root.dataset.lang);
  document.getElementById("lang").onclick = () => { const v = root.dataset.lang === "he" ? "en" : "he"; lang(v); save("lang", v); };
  document.getElementById("theme").onclick = () => { const v = root.dataset.theme === "dark" ? "light" : "dark"; root.dataset.theme = v; save("theme", v); };

  const copy = document.getElementById("copy");
  if (copy) copy.onclick = async () => {
    try { await navigator.clipboard.writeText(copy.dataset.url); } catch { return; }
    copy.classList.add("done");
    copy.querySelectorAll("[data-done]").forEach(s => { s.dataset.was ??= s.textContent; s.textContent = s.dataset.done; });
    setTimeout(() => copy.querySelectorAll("[data-done]").forEach(s => s.textContent = s.dataset.was), 1600);
  };

  if (search) search.oninput = () => {
    const words = search.value.toLowerCase().split(/\s+/).filter(Boolean);
    let any = false;
    document.querySelectorAll("section.group").forEach(g => {
      let n = 0;
      g.querySelectorAll("li").forEach(li => { const ok = words.every(w => li.dataset.s.includes(w)); li.hidden = !ok; n += ok; });
      g.hidden = !n; g.querySelector(".n").textContent = n; any ||= n > 0;
    });
    document.getElementById("none").hidden = any;
  };
})();
