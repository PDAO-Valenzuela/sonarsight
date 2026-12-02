import { useEffect, useId } from 'react';
import { XClose } from '@untitledui/icons';
import { Badge } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';

const CATEGORY_COLOR = {
  Bug: 'error',
  Suggestion: 'blue',
  Usability: 'purple',
  General: 'gray',
};
const catColor = (cat) => CATEGORY_COLOR[cat] ?? 'gray';

const sentimentColor = (tone) => {
  if (tone === 'error') return 'error';
  if (tone === 'tertiary') return 'warning';
  if (tone === 'none') return 'gray';
  return 'success';
};

const getInitials = (name) => {
  if (!name) return 'NA';
  const parts = name.trim().split(' ').filter(Boolean);
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

export default function UserDetailPanel({ userName, reports, onClose }) {
  const titleId = useId();

  useEffect(() => {
    if (!userName) return undefined;
    const onKey = (event) => {
      if (event.key === 'Escape') onClose?.();
    };
    window.addEventListener('keydown', onKey);
    document.getElementById('user-detail-panel')?.focus();
    return () => window.removeEventListener('keydown', onKey);
  }, [userName, onClose]);

  if (!userName) return null;
  const userReports = reports
    .filter((r) => r.name === userName)
    .slice()
    .sort((a, b) => b.timestamp - a.timestamp);

  const pos = userReports.filter((r) => r.tag === 'Positive').length;
  const neg = userReports.filter((r) => r.tag === 'Negative').length;
  const neu = userReports.filter((r) => r.tag === 'Neutral').length;

  return (
    <>
      <div
        className="fixed inset-0 z-[60] bg-overlay/70 backdrop-blur-sm"
        onClick={onClose}
        aria-hidden="true"
      />
      <div
        id="user-detail-panel"
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        tabIndex={-1}
        className="fixed top-0 right-0 z-[70] flex h-full w-full max-w-[480px] flex-col overflow-hidden border-l border-secondary bg-primary shadow-xl outline-none"
      >
        <div className="flex flex-shrink-0 items-center justify-between border-b border-secondary px-6 py-5">
          <div className="flex items-center gap-3">
            <div className="flex size-10 items-center justify-center rounded-full bg-brand-primary text-sm font-semibold text-brand-secondary">
              {getInitials(userName)}
            </div>
            <div>
              <h2 id={titleId} className="font-display font-semibold text-primary">{userName}</h2>
              <p className="text-xs text-tertiary">{userReports.length} report{userReports.length !== 1 ? 's' : ''}</p>
              {userReports[0]?.visionType && userReports[0].visionType !== 'Not provided' ? (
                <p className="mt-1 text-xs text-secondary">Vision type: {userReports[0].visionType}</p>
              ) : null}
            </div>
          </div>
          <Button color="tertiary" size="sm" iconLeading={XClose} onClick={onClose} aria-label="Close" />
        </div>

        <div className="flex flex-shrink-0 gap-3 border-b border-secondary px-6 py-4">
          <div className="flex-1 rounded-lg bg-success-primary p-2 text-center">
            <p className="text-lg font-semibold text-success-primary">{pos}</p>
            <p className="text-xs font-medium uppercase text-success-primary">Positive</p>
          </div>
          <div className="flex-1 rounded-lg bg-warning-primary p-2 text-center">
            <p className="text-lg font-semibold text-warning-primary">{neu}</p>
            <p className="text-xs font-medium uppercase text-warning-primary">Neutral</p>
          </div>
          <div className="flex-1 rounded-lg bg-error-primary p-2 text-center">
            <p className="text-lg font-semibold text-error-primary">{neg}</p>
            <p className="text-xs font-medium uppercase text-error-primary">Negative</p>
          </div>
        </div>

        <div className="flex-1 space-y-4 overflow-y-auto p-6">
          {userReports.length === 0 && (
            <p className="text-sm text-tertiary">No reports found.</p>
          )}
          {userReports.map((r) => (
            <div
              key={r.id}
              className="rounded-2xl border border-secondary bg-secondary p-4 shadow-xs"
            >
              <div className="mb-2 flex flex-wrap items-center justify-between gap-2">
                <div className="flex items-center gap-2">
                  <Badge type="pill-color" color={catColor(r.category)} size="sm">
                    {r.category}
                  </Badge>
                  {r.tag ? (
                    <Badge type="pill-color" color={sentimentColor(r.tone)} size="sm">
                      {r.tag}
                    </Badge>
                  ) : (
                    <span className="text-xs italic text-tertiary">No sentiment</span>
                  )}
                </div>
                <span className="text-xs text-tertiary">{r.timeLabel}</span>
              </div>
              {r.summary
                ? <p className="text-sm leading-relaxed text-secondary">{r.summary}</p>
                : <p className="text-sm italic text-tertiary">(No details provided)</p>
              }
            </div>
          ))}
        </div>
      </div>
    </>
  );
}
