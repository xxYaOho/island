export type BadgeStatus = 'live' | 'idle' | 'offline';

export function renderBadge(status: BadgeStatus, label: string): string {
  return `<span class="badge badge--${status}">${label}</span>`;
}
