export function AppShell({ title, children }: { title: string; children: string }) {
  return `<div class="page-shell">
  <aside class="page-shell__sidebar">Navigation</aside>
  <main class="page-shell__main">
    <header class="page-shell__header"><h1>${title}</h1></header>
    ${children}
  </main>
</div>`;
}
