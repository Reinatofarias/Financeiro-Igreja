// Mostra os lembretes do Proclamai360 no celular. Não guarda páginas nem dados.
self.addEventListener("push", (event) => {
  let m = {};
  try { m = event.data.json(); } catch {}
  event.waitUntil(self.registration.showNotification(m.title || "Proclamai360", {
    body: m.body || "",
    icon: "/360/brand/icone-192.png",
    tag: m.url,
    data: { url: m.url },
  }));
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  // Só abre páginas do próprio sistema.
  const asked = new URL(event.notification.data?.url || "/360/painel", self.location.origin);
  const url = asked.origin === self.location.origin && /^\/(360|financeiro)(\/|$)/.test(asked.pathname) ? asked.href : `${self.location.origin}/360/painel`;
  event.waitUntil((async () => {
    const tabs = await self.clients.matchAll({ type: "window", includeUncontrolled: true });
    const tab = tabs.find((t) => /^\/(360|financeiro)(\/|$)/.test(new URL(t.url).pathname));
    if (tab) {
      await tab.focus();
      if ("navigate" in tab) try { await tab.navigate(url); return; } catch {}
    }
    await self.clients.openWindow(url);
  })());
});
