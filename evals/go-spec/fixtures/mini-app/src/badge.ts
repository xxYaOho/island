export type BadgeStatus = 'live' | 'idle' | 'offline';

export function renderBadge(status: BadgeStatus, label: string): string {
  return `<span class="status-badge status-badge--${status}">${label}</span>`;
}
