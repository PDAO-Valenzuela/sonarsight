import { lazy, Suspense, useCallback, useEffect, useLayoutEffect, useRef, useState } from 'react';
import { authRedirect, supabase, verifyCurrentPassword } from './lib/supabaseClient';
import { checkAdminMembership } from './lib/adminAccess';
import { describeError, insertActivityLog, logActivityError } from './lib/activityLog';
import { validatePasswordStrength } from './lib/passwordPolicy';
import {
  formatCounterfeitDbError,
  loadCounterfeitReports,
  parseCaseDocket,
  saveCounterfeitDocket,
} from './lib/counterfeitIncidents';
import LoginView from './pages/LoginView';
import AppSidebar from './components/AppSidebar';
import UserDetailPanel from './components/UserDetailPanel';
import { ConfirmDialog } from './components/ui/ConfirmDialog';
import { Toast } from './components/ui/Toast';
import { ShellProvider } from './providers/shell-provider';

// Route pages + print shells are lazy so the login screen does not wait on
// MUI charts, masterlist print CSS trees, or unused admin views.
const AccessDeniedView = lazy(() => import('./pages/AccessDeniedView'));
const ActivityView = lazy(() => import('./pages/ActivityView'));
const AppReleaseView = lazy(() => import('./pages/AppReleaseView'));
const CounterfeitReportsView = lazy(() => import('./pages/CounterfeitReportsView'));
const DashboardView = lazy(() => import('./pages/DashboardView'));
const PublicDownloadView = lazy(() => import('./pages/PublicDownloadView'));
const ResetPasswordView = lazy(() => import('./pages/ResetPasswordView'));
const ReportsView = lazy(() => import('./pages/ReportsView'));
const SettingsView = lazy(() => import('./pages/SettingsView'));
const PrintExecutiveMasterlist = lazy(() => import('./components/PrintExecutiveMasterlist'));

const ViewFallback = () => (
  <div className="flex min-h-[50vh] items-center justify-center text-sm text-tertiary" role="status">
    Loading…
  </div>
);

const SESSION_IDLE_MS = 15 * 60 * 1000; // 15 minutes of inactivity → auto sign-out
const SESSION_IDLE_WARN_MS = 13 * 60 * 1000;
const SESSION_IDLE_LOGOUT_FLAG = 'sonarsight_idle_logout';
const PASSWORD_RESET_FLAG = 'sonarsight_password_reset';
const PASSWORD_RECOVERY_FLAG = 'sonarsight_password_recovery';

const AUTH_LINK_ERROR_MESSAGE = 'This reset link is invalid or has expired.';

const APP_VIEWS = new Set(['dashboard', 'counterfeit', 'reports', 'activity', 'release', 'settings']);

const normalizeAppView = (view) => (APP_VIEWS.has(view) ? view : 'dashboard');

const hashPath = () => (window.location.hash || '').replace(/^#\/?/, '').split('?')[0];

const isPublicDownloadHash = () => hashPath() === 'download';

const viewFromLocation = () => {
  const fromState = window.history.state?.view;
  if (fromState && APP_VIEWS.has(fromState)) return fromState;
  const hash = hashPath();
  if (hash && APP_VIEWS.has(hash)) return hash;
  return 'dashboard';
};

const viewToHash = (view) => `#/${normalizeAppView(view)}`;

const POSITIVE_KEYWORDS = new Set([
  // English
  'good', 'great', 'excellent', 'amazing', 'awesome', 'nice', 'love', 'helpful', 'smooth',
  'fast', 'clear', 'easy', 'fixed', 'working', 'resolved', 'improved', 'happy', 'satisfied',
  // Tagalog
  'maganda', 'mabuti', 'maayos', 'mahusay', 'okay', 'ok', 'masaya', 'natuwa', 'salamat',
  'gumagana', 'malinaw', 'madali', 'ayos', 'sulit',
]);

const NEGATIVE_KEYWORDS = new Set([
  // English
  'bad', 'worse', 'worst', 'hate', 'broken', 'bug', 'issue', 'problem', 'error', 'crash',
  'slow', 'lag', 'confusing', 'hard', 'difficult', 'annoying', 'unusable', 'fail', 'failed',
  // Tagalog
  'pangit', 'masama', 'sira', 'palpak', 'mabagal', 'mahirap', 'nakakainis', 'bwisit',
  'nakakabwisit', 'problema', 'aberya', 'mali', 'hindi', 'di', 'ayaw', 'wala',
]);

const POSITIVE_PHRASES = [
  'works well',
  'very good',
  'highly recommended',
  'thank you',
  'sobrang ganda',
  'sobrang ayos',
  'ang galing',
  'maraming salamat',
  'maayos naman',
  'okay naman',
  'malaking tulong',
  'helpful talaga',
];

const NEGATIVE_PHRASES = [
  'not working',
  'does not work',
  'doesnt work',
  'very bad',
  'so bad',
  'too slow',
  'keeps crashing',
  'hindi gumagana',
  'di gumagana',
  'hindi maayos',
  'di maayos',
  'ang bagal',
  'walang kwenta',
  'sobrang bagal',
  'sobrang hirap',
  'ayaw gumana',
  'di ako makagamit',
  'hindi clear',
  'walang voice',
];

const NEGATION_WORDS = new Set(['not', 'no', 'never', 'hindi', 'di', 'wala', 'ayaw']);

const BUG_KEYWORDS = [
  'crash', 'crashed', 'error', 'bug', 'sira', 'dilim', 'camera', 'freeze', 'freezes',
  'blank', 'black screen', 'cannot open', 'di mag-open', 'hindi magbukas', 'force close',
  'nabubug', 'nag-crash', 'walang laman', 'failed', 'exception',
];
const USABILITY_KEYWORDS = [
  'button', 'buttons', 'maliit', 'speech', 'talkback', 'voice', 'mahirap', 'confusing',
  'layout', 'font', 'hindi marinig', 'di marinig', 'navigation', 'menu', 'touch',
  'hard to', 'difficult', 'accessibility', 'screen reader',
];
const SUGGESTION_KEYWORDS = [
  'sana may', 'dagdag', 'suggest', 'suggestion', 'pwede bang', 'please add', 'add feature',
  'improve', 'improvement', 'dapat may', 'wish', 'request', 'feature request', 'iba pang',
];

const normalizeFeedbackText = (text) => (text || '')
  .toLowerCase()
  .normalize('NFD')
  .replace(/[\u0300-\u036f]/g, '')
  .replace(/[^\p{L}\p{N}\s]/gu, ' ')
  .replace(/\s+/g, ' ')
  .trim();

const tokenizeSentiment = (text) => {
  const normalized = normalizeFeedbackText(text);
  return normalized ? normalized.split(' ') : [];
};

const runSentimentAnalysis = (text) => {
  const trimmed = (text || '').trim();
  if (trimmed.length < 4) return { label: 'neutral', score: 0.5 };

  const normalized = normalizeFeedbackText(trimmed);
  const tokens = tokenizeSentiment(trimmed);
  if (!tokens.length) return { label: 'neutral', score: 0.5 };

  let pos = 0;
  let neg = 0;

  for (const phrase of POSITIVE_PHRASES) {
    if (normalized.includes(phrase)) pos += 2;
  }
  for (const phrase of NEGATIVE_PHRASES) {
    if (normalized.includes(phrase)) neg += 2;
  }

  for (let i = 0; i < tokens.length; i += 1) {
    const word = tokens[i];
    const prev = i > 0 ? tokens[i - 1] : '';
    const prevIsNegation = NEGATION_WORDS.has(prev);

    if (POSITIVE_KEYWORDS.has(word)) {
      if (prevIsNegation) {
        neg += 1;
      } else {
        pos += 1;
      }
      continue;
    }

    if (NEGATIVE_KEYWORDS.has(word)) {
      if (prevIsNegation && !['hindi', 'di', 'wala', 'ayaw'].includes(word)) {
        pos += 1;
      } else {
        neg += 1;
      }
    }
  }

  const delta = pos - neg;
  const label = delta > 0 ? 'positive' : delta < 0 ? 'negative' : 'neutral';
  const magnitude = (pos + neg) > 0 ? Math.min(1, Math.abs(delta) / (pos + neg)) : 0;
  const score = label === 'positive'
    ? 0.5 + (0.5 * magnitude)
    : label === 'negative'
      ? 0.5 - (0.5 * magnitude)
      : 0.5;

  return { label, score };
};

const classifyFeedbackCategory = (text) => {
  const normalized = normalizeFeedbackText(text);
  if (!normalized || normalized.length < 4) return 'general';

  let bug = 0;
  let usability = 0;
  let suggestion = 0;

  for (const phrase of BUG_KEYWORDS) {
    if (normalized.includes(phrase)) bug += phrase.includes(' ') ? 2 : 1;
  }
  for (const phrase of USABILITY_KEYWORDS) {
    if (normalized.includes(phrase)) usability += phrase.includes(' ') ? 2 : 1;
  }
  for (const phrase of SUGGESTION_KEYWORDS) {
    if (normalized.includes(phrase)) suggestion += phrase.includes(' ') ? 2 : 1;
  }

  const best = Math.max(bug, usability, suggestion);
  if (best <= 0) return 'general';
  if (bug === best) return 'bug';
  if (usability === best) return 'usability';
  if (suggestion === best) return 'suggestion';
  return 'general';
};

const defaultUsername = 'PDAO Administrator';
const toTitleCase = (value) => {
  if (!value) return '';
  return value
    .replace(/_/g, ' ')
    .split(' ')
    .filter(Boolean)
    .map((part) => part[0].toUpperCase() + part.slice(1))
    .join(' ');
};

const getInitials = (value) => {
  if (!value) return 'PD';
  const parts = value.trim().split(' ').filter(Boolean);
  if (parts.length === 1) return parts[0].slice(0, 2).toUpperCase();
  return `${parts[0][0]}${parts[parts.length - 1][0]}`.toUpperCase();
};

const adminNameStorageKey = (userId) => `sonarsight_admin_name_${userId}`;

const readCachedAdminName = (userId) => {
  if (!userId) return '';
  try {
    return localStorage.getItem(adminNameStorageKey(userId)) || '';
  } catch {
    return '';
  }
};

const writeCachedAdminName = (userId, name) => {
  if (!userId || !name) return;
  try {
    localStorage.setItem(adminNameStorageKey(userId), name);
  } catch {
    /* ignore */
  }
};

const formatRelativeTime = (isoString) => {
  if (!isoString) return 'Unknown';
  const date = new Date(isoString);
  if (Number.isNaN(date.getTime())) return 'Unknown';
  const diff = Date.now() - date.getTime();
  const minutes = Math.floor(diff / 60000);
  if (minutes < 1) return 'Just now';
  if (minutes < 60) return `${minutes}m ago`;
  const hours = Math.floor(minutes / 60);
  if (hours < 24) return `${hours}h ago`;
  const days = Math.floor(hours / 24);
  if (days < 7) return `${days}d ago`;
  return date.toLocaleDateString('en-US', {
    timeZone: 'Asia/Manila',
    month: 'short',
    day: '2-digit',
    year: 'numeric',
  });
};

const formatTimestamp = (isoString) => {
  if (!isoString) return { date: 'Unknown', time: 'Unknown' };
  const date = new Date(isoString);
  if (Number.isNaN(date.getTime())) return { date: 'Unknown', time: 'Unknown' };
  return {
    date: date.toLocaleDateString('en-US', {
      timeZone: 'Asia/Manila',
      month: 'short',
      day: 'numeric',
      year: 'numeric',
    }),
    time: date.toLocaleTimeString('en-US', {
      timeZone: 'Asia/Manila',
      hour: 'numeric',
      minute: '2-digit',
      hour12: true,
    }),
  };
};

const formatVisionType = (raw) => {
  const value = String(raw || '').trim();
  if (!value) return 'Not provided';
  const lower = value.toLowerCase();
  if (lower.includes('total') || lower === 'blind') return 'Totally Blind';
  if (lower.includes('partial') || lower.includes('low vision')) return 'Low Vision';
  if (lower.includes('prefer') || lower.includes('undisclosed')) return 'Prefer not to say';
  return value;
};

const mapReportRow = (row) => {
  const categoryLabel = toTitleCase(row?.category);
  const rawText = (row?.report_text || '').trim();
  const hasText = rawText.length >= 4;
  const rawSentiment = (row?.sentiment || '').toLowerCase();
  const scored = ['positive', 'neutral', 'negative'].includes(rawSentiment);
  const sentimentLabel = hasText && scored
    ? toTitleCase(rawSentiment)
    : (hasText ? null : null);
  const name = row?.source_ref?.trim() || 'Unknown Reporter';
  const tone = !hasText
    ? 'none'
    : rawSentiment === 'negative'
      ? 'error'
      : rawSentiment === 'neutral'
        ? 'tertiary'
        : rawSentiment === 'positive'
          ? 'primary'
          : 'none';
  const sentimentScore = hasText && typeof row?.sentiment_score === 'number' ? row.sentiment_score : null;
  const createdAt = row?.created_at || null;

  return {
    id: row?.id,
    initials: getInitials(name),
    name,
    category: categoryLabel || 'General',
    tag: sentimentLabel,
    tone,
    timeLabel: formatRelativeTime(createdAt),
    timestamp: createdAt ? new Date(createdAt).getTime() : 0,
    summary: rawText || null,
    isRead: Boolean(row?.is_read),
    sentimentScore,
    device: row?.device?.trim() || 'Not provided',
    appVersion: row?.app_version?.trim() || 'Not provided',
    screen: row?.screen?.trim() || 'Not provided',
    network: row?.network?.trim() || 'Not provided',
    visionType: formatVisionType(row?.vision_type),
  };
};

const ACTIVITY_ACTION_LABELS = {
  login: 'Login',
  logout: 'Logout',
  idle_logout: 'Idle Logout',
  login_failed: 'Failed Login',
  username_changed: 'Username Changed',
  password_changed: 'Password Changed',
  password_reset: 'Password Reset',
  username_change_failed: 'Username Change Failed',
  password_change_failed: 'Password Change Failed',
  load_reports_failed: 'Feedback Load Failed',
  load_activity_failed: 'Activity Logs Load Failed',
  load_cases_failed: 'Counterfeit Cases Load Failed',
  case_save_failed: 'Case Save Failed',
  report_update_failed: 'Feedback Update Failed',
  export_failed: 'Export Failed',
};

const activityCategory = (eventType, rawAction, row) => {
  if (eventType === 'login' || eventType === 'logout' || rawAction === 'login_failed') return 'auth';
  if (/export/i.test(rawAction)) return 'exports';
  if (row?.counterfeit_report_id || /case/i.test(rawAction)) return 'cases';
  if (eventType === 'report_reviewed' || /report|feedback/i.test(rawAction)) return 'feedback';
  if (/username|password/i.test(rawAction)) return 'settings';
  if (/apk/i.test(rawAction)) return 'release';
  return 'other';
};

const mapActivityRow = (row) => {
  const metadata = row?.metadata || {};
  const eventType = row?.event_type || 'other';
  const rawAction = String(metadata.action || eventType);
  const isFailedLogin = rawAction === 'login_failed';
  const name = (isFailedLogin && metadata.attempted_email) || metadata.admin_name || 'Admin';
  const adminId = isFailedLogin
    ? 'Not signed in'
    : metadata.admin_code || (row?.admin_id ? row.admin_id.slice(0, 8).toUpperCase() : 'Unknown');
  const { date, time } = formatTimestamp(row?.created_at);
  let action = ACTIVITY_ACTION_LABELS[rawAction] || toTitleCase(rawAction);
  let detail = metadata.detail || '';
  if (isFailedLogin && metadata.locked) action = 'Failed Login (Locked Out)';
  // Case and export rows store a full sentence as the action; keep the badge
  // short and move the specifics underneath so the table does not overflow.
  const caseUpdate = rawAction.match(/^Updated Case (.+)$/i);
  const exportAction = rawAction.match(/^Exported (.+)$/i);
  if (caseUpdate) {
    action = 'Case Updated';
    detail = detail || caseUpdate[1];
  } else if (exportAction) {
    action = 'Exported';
    detail = detail || exportAction[1];
  }
  // Older rows saved manual sign-outs as "idle"; only idle_logout is a timeout.
  const status = eventType === 'logout'
    ? (rawAction === 'idle_logout' ? 'idle' : 'ok')
    : metadata.status || 'ok';

  return {
    id: row?.id ?? crypto.randomUUID(),
    initials: getInitials(name),
    name,
    adminId,
    action,
    rawAction,
    category: activityCategory(eventType, rawAction, row),
    detail,
    eventType,
    date,
    time,
    createdAt: row?.created_at || null,
    timeLabel: formatRelativeTime(row?.created_at),
    ip: row?.ip_address || '-',
    location: metadata.location || 'Unknown',
    status,
  };
};

export default function App() {
  const [sessionReady, setSessionReady] = useState(false);
  const [session, setSession] = useState(null);
  // True while the admin is signed in through a password reset link and has
  // not yet chosen a new password; the dashboard stays locked until then.
  const [passwordRecovery, setPasswordRecovery] = useState(() => {
    if (authRedirect.isRecovery) return true;
    try {
      return sessionStorage.getItem(PASSWORD_RECOVERY_FLAG) === '1';
    } catch {
      return false;
    }
  });
  const [authLinkError, setAuthLinkError] = useState(() => (
    authRedirect.error ? AUTH_LINK_ERROR_MESSAGE : ''
  ));
  const [showPublicDownload, setShowPublicDownload] = useState(() => isPublicDownloadHash());
  const [currentView, setCurrentView] = useState(() => viewFromLocation());
  const [reportCategory, setReportCategory] = useState('All');
  const [reportSort, setReportSort] = useState('recent');
  const [showSettingsConfirm, setShowSettingsConfirm] = useState(false);
  const [showSettingsSaved, setShowSettingsSaved] = useState(false);
  const [showSignOutConfirm, setShowSignOutConfirm] = useState(false);
  const [expandedReportId, setExpandedReportId] = useState(null);
  const [reports, setReports] = useState([]);
  const [activityLogs, setActivityLogs] = useState([]);
  const [reportsLoading, setReportsLoading] = useState(false);
  const [activityLoading, setActivityLoading] = useState(false);
  const [reportsError, setReportsError] = useState('');
  const [activityError, setActivityError] = useState('');
  const [activityInsertError, setActivityInsertError] = useState('');
  const [settingsError, setSettingsError] = useState('');
  const [activityReloadKey, setActivityReloadKey] = useState(0);
  const [reportsReloadKey, setReportsReloadKey] = useState(0);
  const [settingsSavedMessage, setSettingsSavedMessage] = useState('');
  const [username, setUsername] = useState(defaultUsername);
  const [currentPassword, setCurrentPassword] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [confirmPassword, setConfirmPassword] = useState('');
  const lastUserIdRef = useRef(null);
  const hasLoggedSessionRef = useRef(false);
  const authBootstrappedRef = useRef(false);
  const profileNameRef = useRef(defaultUsername);
  const [adminName, setAdminName] = useState(defaultUsername);
  // Result of the admin_users membership check, keyed by the user it was run
  // for so a new sign-in never reuses another account's verdict.
  const [adminAccess, setAdminAccess] = useState({ userId: null, status: 'unknown' });
  const [adminAccessReloadKey, setAdminAccessReloadKey] = useState(0);
  const sessionUserId = session?.user?.id || null;
  const adminChecked = Boolean(sessionUserId)
    && adminAccess.userId === sessionUserId
    && adminAccess.status !== 'unknown';
  const isAdmin = adminChecked && adminAccess.status === 'granted';
  // Admin data loads key off this so non-admin sessions never query.
  const adminSession = isAdmin && !passwordRecovery ? session : null;
  const adminRole = 'System Administrator';
  const [reportSentiment, setReportSentiment] = useState('All');
  const [selectedUser, setSelectedUser] = useState(null);
  const [counterfeitIncidents, setCounterfeitIncidents] = useState([]);
  const [counterfeitLoading, setCounterfeitLoading] = useState(false);
  const [counterfeitUsedMock, setCounterfeitUsedMock] = useState(false);
  const [counterfeitError, setCounterfeitError] = useState('');
  const [counterfeitReloadKey, setCounterfeitReloadKey] = useState(0);
  const [pendingCaseFocus, setPendingCaseFocus] = useState(null);
  const [pendingCounterfeitFilters, setPendingCounterfeitFilters] = useState(null);
  const [printDossier, setPrintDossier] = useState({
    mode: 'masterlist',
    incidents: [],
    feedback: [],
    includePatternSummary: false,
    meta: {},
  });

  const requestPrintDossier = (payload = {}, includePatternSummaryArg) => {
    const defaultMeta = {
      preparedBy: adminName || 'PDAO Digital Services Unit',
    };
    // Support legacy (incidents[], includePatternSummary) from Counterfeit
    if (Array.isArray(payload)) {
      setPrintDossier({
        mode: 'masterlist',
        incidents: payload,
        feedback: [],
        includePatternSummary: includePatternSummaryArg !== false,
        meta: defaultMeta,
      });
    } else {
      setPrintDossier({
        mode: payload.mode || 'masterlist',
        incidents: Array.isArray(payload.incidents) ? payload.incidents : [],
        feedback: Array.isArray(payload.feedback) ? payload.feedback : [],
        includePatternSummary: payload.includePatternSummary !== false,
        meta: { ...defaultMeta, ...(payload.meta || {}) },
      });
    }
    window.setTimeout(() => window.print(), 100);
  };

  // Session idle timeout (no prompt — sign out automatically)
  const [toast, setToast] = useState(null);
  const toastTimerRef = useRef(null);
  const idleTimerRef = useRef(null);
  const idleWarnTimerRef = useRef(null);
  const handleSignOutRef = useRef(null);
  const currentViewRef = useRef(currentView);
  const historyReadyRef = useRef(false);

  useEffect(() => {
    currentViewRef.current = currentView;
  }, [currentView]);

  // Survives a page refresh so the reset screen cannot be skipped by reloading.
  useEffect(() => {
    try {
      if (passwordRecovery) sessionStorage.setItem(PASSWORD_RECOVERY_FLAG, '1');
      else sessionStorage.removeItem(PASSWORD_RECOVERY_FLAG);
    } catch {
      // Ignore storage errors.
    }
  }, [passwordRecovery]);

  const applyViewFromHistory = useCallback((event) => {
    const view = event?.state?.view
      ? normalizeAppView(event.state.view)
      : viewFromLocation();
    currentViewRef.current = view;
    setCurrentView(view);
    if (view !== 'counterfeit') {
      setPendingCaseFocus(null);
      setPendingCounterfeitFilters(null);
    }
    if (view !== 'reports') {
      setExpandedReportId(null);
      setSelectedUser(null);
    }
  }, []);

  const ensureHistoryReady = useCallback(() => {
    if (historyReadyRef.current) return;
    // Leave the public download hash alone so #/download stays shareable.
    if (isPublicDownloadHash()) return;
    historyReadyRef.current = true;
    const initial = normalizeAppView(viewFromLocation());
    currentViewRef.current = initial;
    setCurrentView(initial);
    window.history.replaceState({ view: initial }, '', viewToHash(initial));
  }, []);

  const navigateToView = useCallback((view, { replace = false } = {}) => {
    ensureHistoryReady();
    const next = normalizeAppView(view);
    const prev = currentViewRef.current;
    const leavingDashboard = prev === 'dashboard' && next !== 'dashboard';
    const url = viewToHash(next);
    const state = { view: next };

    currentViewRef.current = next;
    setCurrentView(next);

    if (replace) {
      window.history.replaceState(state, '', url);
      return;
    }

    if (leavingDashboard) {
      // Keep dashboard in the history stack so browser back returns here.
      if (window.history.state?.view !== 'dashboard') {
        window.history.replaceState({ view: 'dashboard' }, '', viewToHash('dashboard'));
      }
      window.history.pushState(state, '', url);
      return;
    }

    if (next !== prev) {
      window.history.pushState(state, '', url);
    }
  }, [ensureHistoryReady]);

  useEffect(() => {
    const syncPublicDownload = () => setShowPublicDownload(isPublicDownloadHash());
    window.addEventListener('hashchange', syncPublicDownload);
    window.addEventListener('popstate', syncPublicDownload);
    return () => {
      window.removeEventListener('hashchange', syncPublicDownload);
      window.removeEventListener('popstate', syncPublicDownload);
    };
  }, []);

  useLayoutEffect(() => {
    if (!session?.user?.id) {
      historyReadyRef.current = false;
      return undefined;
    }
    ensureHistoryReady();

    const onPopState = (event) => {
      if (isPublicDownloadHash()) {
        setShowPublicDownload(true);
        return;
      }
      setShowPublicDownload(false);
      applyViewFromHistory(event);
    };

    window.addEventListener('popstate', onPopState);
    return () => window.removeEventListener('popstate', onPopState);
  }, [session?.user?.id, applyViewFromHistory, ensureHistoryReady]);

  const reportCategories = ['All', ...Array.from(new Set(reports.map((r) => r.category)))];
  const filteredReports = reports
    .filter((r) => reportCategory === 'All' || r.category === reportCategory)
    .filter((r) => {
      if (reportSentiment === 'All') return true;
      if (reportSentiment === 'None') return !r.tag;
      return r.tag === reportSentiment;
    })
    .slice()
    .sort((a, b) => reportSort === 'recent' ? b.timestamp - a.timestamp : a.timestamp - b.timestamp);

  const totalReports = reports.length;
  const unreadReports = reports.filter((report) => !report.isRead).length;

  const showToast = (next) => {
    if (toastTimerRef.current) clearTimeout(toastTimerRef.current);
    setToast(next);
    toastTimerRef.current = setTimeout(() => setToast(null), 3500);
  };

  // Reads refs so load effects that captured an older render still log the current admin.
  const logError = (action, error, extra = {}) => {
    const { counterfeitReportId, ...rest } = extra;
    logActivityError({
      adminId: lastUserIdRef.current,
      adminName: profileNameRef.current || defaultUsername,
      action,
      error,
      extra: rest,
      counterfeitReportId,
    }).then((result) => {
      if (!result?.skipped && !result?.error) setActivityReloadKey((prev) => prev + 1);
    });
  };

  const handleExport = async (rows, filename, header, mapRow, format = 'csv') => {
    const isExcel = format === 'excel' || format === 'xlsx';
    const outputName = isExcel ? filename.replace(/\.csv$/i, '.xlsx') : filename;
    const rowCount = `${rows.length} row${rows.length === 1 ? '' : 's'}`;
    try {
      if (isExcel) {
        const { downloadExcelWorkbook } = await import('./lib/exportSpreadsheet.js');
        downloadExcelWorkbook(rows, filename, header, mapRow);
      } else {
        const csvCell = (value) => {
          let text = String(value ?? '');
          if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`;
          return `"${text.replace(/"/g, '""')}"`;
        };
        const body = rows.map(mapRow);
        const csv = [header, ...body]
          .map((line) => line.map((v) => csvCell(v)).join(','))
          .join('\n');
        const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
        const link = document.createElement('a');
        link.href = URL.createObjectURL(blob);
        link.download = filename;
        link.click();
        URL.revokeObjectURL(link.href);
      }
    } catch (error) {
      showToast({
        tone: 'error',
        title: 'Export failed',
        description: `${outputName}: ${describeError(error)}`,
      });
      logError('export_failed', error, { file: outputName });
      return;
    }
    showToast({
      tone: 'success',
      title: 'Export ready',
      description: `${outputName} (${rowCount}).`,
    });
    logExportActivity(`Exported ${outputName} (${rowCount})`);
  };

  const handleConfirmSave = async () => {
    setShowSettingsConfirm(false);
    setSettingsError('');
    const adminId = session?.user?.id || lastUserIdRef.current;
    const trimmedName = username.trim();
    const trimmedPassword = newPassword.trim();
    const trimmedConfirm = confirmPassword.trim();
    const actions = [];
    let firstError = '';

    if (!adminId) {
      setSettingsError('Missing admin session. Please sign in again.');
      return;
    }

    if (!trimmedName) {
      setSettingsError('Username is required.');
      return;
    }

    if (trimmedPassword) {
      const strength = validatePasswordStrength(trimmedPassword);
      if (!strength.ok) {
        setSettingsError(strength.message);
        return;
      }
      if (trimmedPassword !== trimmedConfirm) {
        setSettingsError('Confirm password must match the new password.');
        return;
      }
      // Checked before anything is saved so a wrong current password never
      // leaves the profile half-updated.
      const { error: verifyError } = await verifyCurrentPassword(
        session?.user?.email || '',
        currentPassword,
      );
      if (verifyError) {
        const wrongPassword = verifyError.code === 'invalid_credentials'
          || /invalid login credentials/i.test(verifyError.message || '');
        setSettingsError(
          wrongPassword
            ? 'Current password is incorrect. Your password was not changed.'
            : `Could not verify your current password: ${describeError(verifyError)}`,
        );
        logError('password_change_failed', wrongPassword ? 'Current password was incorrect' : verifyError);
        return;
      }
    }

    if (trimmedName && trimmedName !== profileNameRef.current) {
      const { error } = await supabase
        .from('admin_profiles')
        .upsert({ user_id: adminId, display_name: trimmedName }, { onConflict: 'user_id' });
      if (error) {
        firstError = firstError || `Username was not saved: ${describeError(error)}`;
        logError('username_change_failed', error);
      } else {
        setAdminName(trimmedName);
        profileNameRef.current = trimmedName;
        writeCachedAdminName(adminId, trimmedName);
        actions.push('username_changed');
      }
    }

    if (trimmedPassword) {
      const { error } = await supabase.auth.updateUser({ password: trimmedPassword });
      if (error) {
        firstError = firstError || `Password was not changed: ${describeError(error)}`;
        logError('password_change_failed', error);
      } else {
        actions.push('password_changed');
      }
    }

    if (firstError) {
      setSettingsError(firstError);
      return;
    }

    if (!actions.length) {
      setSettingsError('No changes to save.');
      return;
    }

    if (actions.length) {
      for (const action of actions) {
        const { error } = await insertActivityLog({
          eventType: 'admin_action',
          adminId,
          adminName: trimmedName || adminName,
          status: 'ok',
          action,
        });
        if (error) {
          setActivityInsertError(error.message);
        }
      }
      setActivityReloadKey((prev) => prev + 1);
    }

    if (actions.includes('password_changed') && actions.includes('username_changed')) {
      setSettingsSavedMessage('Profile and password updated.');
    } else if (actions.includes('password_changed')) {
      setSettingsSavedMessage('Password updated.');
    } else {
      setSettingsSavedMessage('Username updated.');
    }

    setShowSettingsSaved(true);
    setTimeout(() => setShowSettingsSaved(false), 4000);
    setCurrentPassword('');
    setNewPassword('');
    setConfirmPassword('');
  };

  const markReportRead = async (reportId) => {
    if (!reportId) return;
    const target = reports.find((report) => report.id === reportId);
    if (target?.isRead) return;

    const { error } = await supabase
      .from('user_reports')
      .update({ is_read: true })
      .eq('id', reportId);

    if (error) {
      showToast({
        tone: 'error',
        title: 'Could not mark feedback as read',
        description: describeError(error),
      });
      logError('report_update_failed', error, { report_id: reportId });
      return;
    }

    setReports((prev) => prev.map((report) => (
      report.id === reportId ? { ...report, isRead: true } : report
    )));

    insertActivityLog({
      eventType: 'report_reviewed',
      adminId: session?.user?.id || lastUserIdRef.current,
      adminName,
      status: 'ok',
      action: 'Reviewed feedback report',
      userReportId: reportId,
    }).catch(() => {});
  };

  const toggleReportDetails = (reportId) => {
    setExpandedReportId((prev) => {
      const next = prev === reportId ? null : reportId;
      if (next) {
        markReportRead(reportId);
      }
      return next;
    });
  };

  const markAllReportsRead = async () => {
    const unreadIds = reports.filter((report) => !report.isRead).map((report) => report.id);
    if (!unreadIds.length) return;

    const { error } = await supabase
      .from('user_reports')
      .update({ is_read: true })
      .in('id', unreadIds);

    if (error) {
      showToast({
        tone: 'error',
        title: 'Could not mark feedback as read',
        description: describeError(error),
      });
      logError('report_update_failed', error, { report_count: unreadIds.length });
      return;
    }

    setReports((prev) => prev.map((report) => ({ ...report, isRead: true })));
  };

  const handleOpenReports = () => {
    navigateToView('reports');
    markAllReportsRead();
  };

  const handleSaveDocket = async (row, updates) => {
    const prevStatus = row.status;
    const prevFinding = row.finding;
    const parsedDocket = updates.investigation_findings
      ? parseCaseDocket(updates.investigation_findings)
      : null;
    const nextFinding = updates.finding || parsedDocket?.finding || row.finding;
    // Merge onto the latest row in state so a stale blur save cannot wipe a
    // concurrent Close / Reopen that already updated the list.
    setCounterfeitIncidents((prev) => prev.map((item) => {
      if (item.id !== row.id) return item;
      return {
        ...item,
        ...updates,
        status: updates.status !== undefined ? updates.status : item.status,
        finding: nextFinding || item.finding,
        photos: parsedDocket ? parsedDocket.photos : item.photos,
      };
    }));

    const statusChanged = Boolean(updates.status && updates.status !== prevStatus);
    const findingChanged = Boolean(nextFinding && nextFinding !== prevFinding);

    if (!row.is_mock && !counterfeitUsedMock) {
      const { error } = await saveCounterfeitDocket(row.id, updates);
      if (error) {
        const caseLabel = row.case_number || row.id;
        const migrationHint = formatCounterfeitDbError(error.message);
        const message = migrationHint && migrationHint !== error.message
          ? migrationHint
          : `Unable to save case ${caseLabel}: ${describeError(error)}`;
        setCounterfeitIncidents((prev) => prev.map((item) => (
          item.id === row.id
            ? {
              ...item,
              status: statusChanged ? prevStatus : item.status,
              finding: findingChanged ? prevFinding : item.finding,
            }
            : item
        )));
        setCounterfeitError(message);
        logError('case_save_failed', error, {
          case_number: row.case_number || null,
          counterfeitReportId: row.id,
        });
        throw new Error(message);
      }
      setCounterfeitError('');
    }

    if (statusChanged || findingChanged) {
      const caseId = row.case_number || row.id || 'case';
      const statusPart = updates.status || prevStatus || 'Updated';
      const findingPart = findingChanged ? ` / ${nextFinding}` : '';
      insertActivityLog({
        eventType: 'admin_action',
        adminId: session?.user?.id || lastUserIdRef.current,
        adminName,
        status: 'ok',
        action: `Updated Case ${caseId} to ${statusPart}${findingPart}`,
        counterfeitReportId: row.is_mock ? null : row.id,
      }).catch(() => {});
    }
  };

  const openReportFromDashboard = (reportId) => {
    if (!reportId) return;
    handleOpenReports();
    setExpandedReportId(reportId);
    markReportRead(reportId);
  };

  const openIncidentFromDashboard = (focus) => {
    if (!focus?.id && !focus?.case_number) {
      navigateToView('counterfeit');
      return;
    }
    setPendingCaseFocus({
      id: focus.id ?? null,
      case_number: focus.case_number ?? null,
    });
    navigateToView('counterfeit');
  };

  const navigateDashboardFilter = (target = {}) => {
    if (target.view === 'counterfeit') {
      setPendingCounterfeitFilters({
        statusFilter: target.statusFilter || 'all',
        barangayFilter: target.barangayFilter || 'all',
        denomFilter: target.denomFilter || 'all',
        venueFilter: target.venueFilter || 'all',
      });
      navigateToView('counterfeit');
      return;
    }
    if (target.view === 'reports') {
      setReportSentiment(target.sentiment || 'All');
      handleOpenReports();
    }
  };

  const logExportActivity = (action) => {
    if (!action) return;
    insertActivityLog({
      eventType: 'admin_action',
      adminId: session?.user?.id || lastUserIdRef.current,
      adminName,
      status: 'ok',
      action,
    })
      .then(() => setActivityReloadKey((prev) => prev + 1))
      .catch(() => {});
  };

  const handleDashboardExport = (payload) => {
    if (!payload) return;
    if (payload.type === 'empty') {
      showToast({
        tone: 'warning',
        title: 'Nothing to export',
        description: payload.message || 'No rows in the selected range.',
      });
      return;
    }
    if (payload.type === 'toast') {
      showToast({
        tone: payload.tone || 'success',
        title: payload.title || 'Ready',
        description: payload.description || '',
      });
      if (payload.auditAction) logExportActivity(payload.auditAction);
    }
  };

  const handleSignOut = async ({ reason } = {}) => {
    // Log the logout BEFORE clearing auth so RLS allows the insert.
    const adminId = session?.user?.id || lastUserIdRef.current;
    try {
      await insertActivityLog({
        eventType: 'logout',
        adminId,
        adminName,
        status: reason === 'idle' ? 'idle' : 'ok',
        action: reason === 'idle' ? 'idle_logout' : 'logout',
      });
    } catch {
      // Never block sign-out on a failed log.
    }
    if (reason === 'idle') {
      try {
        sessionStorage.setItem(SESSION_IDLE_LOGOUT_FLAG, '1');
      } catch {
        // Ignore storage errors.
      }
    }
    // Sign out — the SIGNED_OUT auth event will call setSession(null).
    await supabase.auth.signOut();
    // Fallback in case SIGNED_OUT event doesn't fire.
    setSession(null);
    setSessionReady(true);
  };
  handleSignOutRef.current = handleSignOut;

  // Session initialization and auth state changes
  useEffect(() => {
    let mounted = true;
    const safetyTimer = setTimeout(() => {
      if (mounted) setSessionReady(true);
    }, 1500);

    // Initial load: restore session from storage. Supabase will automatically
    // refresh the access token if it has expired — do NOT manually sign out
    // based on expires_at, as that would evict valid refresh tokens.
    // Mark restored sessions as already-logged so SIGNED_IN from remount /
    // INITIAL_SESSION does not create duplicate login activity rows.
    supabase.auth.getSession().then(({ data }) => {
      if (!mounted) return;
      const s = data.session ?? null;
      if (s?.user?.id) {
        lastUserIdRef.current = s.user.id;
        hasLoggedSessionRef.current = true;
        setSession(s);
      } else {
        setSession(null);
      }
      authBootstrappedRef.current = true;
      setSessionReady(true);
    }).catch((e) => {
      console.log('[Auth] getSession error:', e.message);
      if (!mounted) return;
      authBootstrappedRef.current = true;
      setSession(null);
      setSessionReady(true);
    });

    // Auth state listener: use the session from the event directly,
    // never re-fetch, to avoid spurious re-renders that break loading state.
    // Login activity is logged once per auth session only (hasLoggedSessionRef).
    const { data: listener } = supabase.auth.onAuthStateChange((event, s) => {
      if (!mounted) return;
      if (event === 'SIGNED_OUT' || event === 'USER_DELETED') {
        hasLoggedSessionRef.current = false;
        lastUserIdRef.current = null;
        setSession(null);
        setSessionReady(true);
        return;
      }
      if (event === 'PASSWORD_RECOVERY' && s?.user?.id) {
        lastUserIdRef.current = s.user.id;
        hasLoggedSessionRef.current = true;
        setPasswordRecovery(true);
        setSession(s);
        setSessionReady(true);
        return;
      }
      // Ignore token refreshes and profile updates for activity logging.
      if (event === 'TOKEN_REFRESHED' || event === 'USER_UPDATED' || event === 'INITIAL_SESSION') {
        if (s?.user?.id) {
          lastUserIdRef.current = s.user.id;
          if (event === 'INITIAL_SESSION') {
            hasLoggedSessionRef.current = true;
          }
          setSession((prev) => {
            if (!prev) return s;
            if (prev.access_token === s.access_token) return prev;
            return s;
          });
          setSessionReady(true);
        }
        return;
      }
      if (event === 'SIGNED_IN' && s?.user?.id) {
        lastUserIdRef.current = s.user.id;
        setSession(s);
        setSessionReady(true);
        // Before bootstrap completes, treat SIGNED_IN as session restore (no log).
        // After bootstrap, log only once for a real credential sign-in.
        if (!authBootstrappedRef.current || hasLoggedSessionRef.current) {
          hasLoggedSessionRef.current = true;
          return;
        }
        hasLoggedSessionRef.current = true;
        insertActivityLog({
          eventType: 'login',
          adminId: s.user.id,
          adminName: profileNameRef.current || defaultUsername,
          status: 'ok',
          action: 'login',
        }).then(({ error }) => {
          if (error) setActivityInsertError(error.message);
          setActivityReloadKey((prev) => prev + 1);
        });
        return;
      }
      // Other events: update session reference only if the user ID matches.
      if (s?.user?.id && s.user.id === lastUserIdRef.current) {
        setSession((prev) => {
          if (!prev) return s;
          if (prev.access_token === s.access_token) return prev;
          return s;
        });
        return;
      }
      if (s?.user?.id) {
        lastUserIdRef.current = s.user.id;
        setSession(s);
        setSessionReady(true);
      }
    });

    return () => {
      mounted = false;
      clearTimeout(safetyTimer);
      listener?.subscription?.unsubscribe();
    };
  }, []);

  // Reports data — only re-fetches when the session changes or a forced
  // refresh is requested. Activity log reloads never affect this.
  useEffect(() => {
    if (!adminSession) return;
    let mounted = true;
    const loadReports = async () => {
      setReportsLoading(true);
      try {
        const { data, error } = await supabase
          .from('user_reports')
          .select('*')
          .order('created_at', { ascending: false })
          .limit(200);
        if (!mounted) return;
        if (error) {
          setReportsError(`Unable to load feedback reports: ${describeError(error)}`);
          setReports([]);
          logError('load_reports_failed', error);
        } else {
          setReportsError('');
          const rows = (data || []).slice();
          const computed = rows.map((r) => {
            const text = typeof r.report_text === 'string' ? r.report_text : '';
            if (text.trim().length < 4) {
              return {
                id: r.id,
                sentiment: 'neutral',
                sentiment_score: 0.5,
                category: (r.category || 'general').toLowerCase(),
              };
            }
            const scoredServer = ['positive', 'neutral', 'negative'].includes(
              String(r.sentiment || '').toLowerCase(),
            );
            const { label, score } = scoredServer
              ? {
                  label: String(r.sentiment || '').toLowerCase(),
                  score: typeof r.sentiment_score === 'number' ? r.sentiment_score : 0.5,
                }
              : runSentimentAnalysis(text);
            const currentCategory = (r.category || 'general').toLowerCase();
            const shouldRecategorize = !currentCategory || currentCategory === 'general';
            const category = shouldRecategorize
              ? classifyFeedbackCategory(text)
              : currentCategory;
            return {
              id: r.id,
              sentiment: label,
              sentiment_score: score,
              category,
            };
          });

          const updates = computed.filter((next) => {
            const current = rows.find((r) => r.id === next.id);
            if (!current) return false;
            const currentScore = typeof current.sentiment_score === 'number' ? current.sentiment_score : null;
            const currentCategory = (current.category || 'general').toLowerCase();
            if (current.sentiment !== next.sentiment) return true;
            if (currentCategory !== next.category) return true;
            if (['positive', 'neutral', 'negative'].includes(String(current.sentiment || '').toLowerCase())) {
              return false;
            }
            if (currentScore === null) return true;
            if (current.sentiment === 'pending_analysis') return true;
            return Math.abs(currentScore - next.sentiment_score) > 0.001;
          });

          if (updates.length > 0) {
            const updateMap = new Map(updates.map((u) => [u.id, u]));
            rows.forEach((r) => {
              const upd = updateMap.get(r.id);
              if (upd) {
                r.sentiment = upd.sentiment;
                r.sentiment_score = upd.sentiment_score;
                r.category = upd.category;
              }
            });

            Promise.all(
              updates.map(({ id, sentiment, sentiment_score, category }) =>
                supabase
                  .from('user_reports')
                  .update({ sentiment, sentiment_score, category })
                  .eq('id', id)
              )
            ).catch((err) => console.warn('Auto sentiment/category persist failed:', err));
          } else {
            computed.forEach((upd) => {
              const row = rows.find((r) => r.id === upd.id);
              if (!row) return;
              row.sentiment = upd.sentiment;
              row.sentiment_score = upd.sentiment_score;
              row.category = upd.category;
            });
          }

          setReports(rows.map(mapReportRow));
        }
      } finally {
        // Always clear loading — the component is still mounted even when
        // the effect closure was superseded by a dependency change.
        setReportsLoading(false);
      }
    };
    loadReports();
    return () => { mounted = false; };
  }, [adminSession, reportsReloadKey]);

  // Activity logs — reloads on login, logout, settings save, etc.
  useEffect(() => {
    if (!adminSession) return;
    let mounted = true;
    const loadActivityLogs = async () => {
      setActivityLoading(true);
      const { data, error } = await supabase
        .from('activity_logs')
        .select('*')
        .order('created_at', { ascending: false })
        .limit(200);
      if (!mounted) return;
      if (error) {
        setActivityError(`Unable to load activity logs: ${describeError(error)}`);
        setActivityLogs([]);
        logError('load_activity_failed', error);
      } else {
        setActivityError('');
        setActivityLogs((data || []).map(mapActivityRow));
      }
      setActivityLoading(false);
    };
    loadActivityLogs();
    return () => { mounted = false; };
  }, [adminSession, activityReloadKey]);

  useEffect(() => {
    if (!adminSession) return;
    let mounted = true;
    const loadIncidents = async () => {
      setCounterfeitLoading(true);
      const { rows, error, rawError } = await loadCounterfeitReports();
      if (!mounted) return;
      if (error) {
        setCounterfeitIncidents([]);
        setCounterfeitUsedMock(false);
        setCounterfeitError(error);
        logError('load_cases_failed', rawError || error);
      } else {
        setCounterfeitIncidents(rows);
        setCounterfeitUsedMock(false);
        setCounterfeitError('');
      }
      setCounterfeitLoading(false);
    };
    loadIncidents();
    return () => { mounted = false; };
  }, [adminSession, counterfeitReloadKey]);

  useEffect(() => {
    if (!adminSession) return;
    const bumpReload = () => setCounterfeitReloadKey((k) => k + 1);
    const onVisibility = () => {
      if (document.visibilityState === 'visible') bumpReload();
    };
    window.addEventListener('focus', bumpReload);
    document.addEventListener('visibilitychange', onVisibility);
    return () => {
      window.removeEventListener('focus', bumpReload);
      document.removeEventListener('visibilitychange', onVisibility);
    };
  }, [adminSession]);

  useEffect(() => {
    if (!adminSession?.user?.id) return;
    const userId = adminSession.user.id;
    let mounted = true;
    const loadProfile = async () => {
      const cachedName = readCachedAdminName(userId);
      const fallbackName = cachedName || defaultUsername;
      const { data, error } = await supabase
        .from('admin_profiles')
        .select('display_name')
        .eq('user_id', userId)
        .maybeSingle();
      if (!mounted) return;
      if (error) {
        setAdminName(fallbackName);
        setUsername(fallbackName);
        profileNameRef.current = fallbackName;
        return;
      }
      const nextName = data?.display_name || fallbackName;
      writeCachedAdminName(userId, nextName);
      setAdminName(nextName);
      setUsername(nextName);
      profileNameRef.current = nextName;
    };
    loadProfile();
    return () => {
      mounted = false;
    };
  }, [adminSession]);

  // Session idle timeout — warning at 13 minutes, sign-out at 15.
  useEffect(() => {
    if (!session) return;

    const clearIdleTimer = () => {
      clearTimeout(idleTimerRef.current);
      clearTimeout(idleWarnTimerRef.current);
    };

    const onIdle = () => {
      void handleSignOutRef.current?.({ reason: 'idle' });
    };

    const resetIdleTimer = () => {
      clearIdleTimer();
      idleWarnTimerRef.current = setTimeout(() => {
        showToast({
          tone: 'info',
          title: 'Session idle',
          description: 'You will be signed out in 2 minutes.',
        });
      }, SESSION_IDLE_WARN_MS);
      idleTimerRef.current = setTimeout(onIdle, SESSION_IDLE_MS);
    };

    const activityEvents = ['mousemove', 'keydown', 'mousedown', 'touchstart', 'scroll'];
    activityEvents.forEach((e) => window.addEventListener(e, resetIdleTimer, { passive: true }));
    resetIdleTimer();

    return () => {
      clearIdleTimer();
      activityEvents.forEach((e) => window.removeEventListener(e, resetIdleTimer));
    };
  }, [session]);

  useEffect(() => {
    if (!sessionUserId) return undefined;
    let mounted = true;
    setAdminAccess({ userId: sessionUserId, status: 'unknown' });
    checkAdminMembership(sessionUserId).then(({ isAdmin: member, error }) => {
      if (!mounted) return;
      if (error) console.error('[Auth] admin_users check failed:', error.message);
      setAdminAccess({
        userId: sessionUserId,
        status: error ? 'error' : member ? 'granted' : 'denied',
      });
      if (!member) return;
      const cachedName = readCachedAdminName(sessionUserId);
      if (cachedName) {
        setAdminName(cachedName);
        setUsername(cachedName);
        profileNameRef.current = cachedName;
      }
    });
    return () => {
      mounted = false;
    };
  }, [sessionUserId, adminAccessReloadKey]);

  const handleDeniedSignOut = async () => {
    await supabase.auth.signOut();
    setSession(null);
    setSessionReady(true);
  };

  const exitPasswordRecovery = async () => {
    // Global sign-out also revokes sessions opened before the reset.
    await supabase.auth.signOut();
    setPasswordRecovery(false);
    setSession(null);
    setSessionReady(true);
  };

  const handlePasswordResetComplete = async () => {
    const adminId = session?.user?.id || lastUserIdRef.current;
    await insertActivityLog({
      eventType: 'admin_action',
      adminId,
      adminName: readCachedAdminName(adminId) || defaultUsername,
      status: 'ok',
      action: 'password_reset',
    });
    try {
      sessionStorage.setItem(PASSWORD_RESET_FLAG, '1');
    } catch {
      // Ignore storage errors.
    }
    await exitPasswordRecovery();
  };

  const signedIn = Boolean(adminSession);
  useEffect(() => {
    if (!signedIn) return undefined;
    let frame = 0;
    let tries = 0;
    const focusHeading = () => {
      const main = document.getElementById('admin-main');
      const heading = main?.querySelector('h1, h2');
      if (heading instanceof HTMLElement) {
        if (!heading.hasAttribute('tabindex')) heading.tabIndex = -1;
        heading.focus({ preventScroll: true });
        return;
      }
      tries += 1;
      if (tries < 30) frame = window.requestAnimationFrame(focusHeading);
    };
    frame = window.requestAnimationFrame(focusHeading);
    return () => window.cancelAnimationFrame(frame);
  }, [signedIn, currentView]);

  const loadingScreen = (
    <div className="flex min-h-screen items-center justify-center bg-secondary text-sm text-tertiary">
      Loading...
    </div>
  );

  if (!sessionReady) return loadingScreen;

  if (passwordRecovery) {
    return (
      <Suspense fallback={<ViewFallback />}>
        <ResetPasswordView
          hasSession={Boolean(session?.user?.id)}
          onComplete={handlePasswordResetComplete}
          onCancel={exitPasswordRecovery}
        />
      </Suspense>
    );
  }

  if (session && !adminChecked) return loadingScreen;

  // Public user download page — no admin login required.
  if (showPublicDownload) {
    return (
      <Suspense fallback={<ViewFallback />}>
        <PublicDownloadView />
      </Suspense>
    );
  }

  if (!session) {
    return (
      <LoginView
        authError={authLinkError}
        onLoginSuccess={(nextSession) => {
          setAuthLinkError('');
          if (nextSession?.user?.id) {
            lastUserIdRef.current = nextSession.user.id;
          }
          setSession(nextSession);
          setSessionReady(true);
        }}
      />
    );
  }

  if (!isAdmin) {
    return (
      <Suspense fallback={<ViewFallback />}>
        <AccessDeniedView
          email={session.user?.email || ''}
          verifyFailed={adminAccess.status === 'error'}
          onRetry={() => setAdminAccessReloadKey((k) => k + 1)}
          onSignOut={handleDeniedSignOut}
        />
      </Suspense>
    );
  }

  const handleDiscardSettings = () => {
    setUsername(profileNameRef.current || defaultUsername);
    setCurrentPassword('');
    setNewPassword('');
    setConfirmPassword('');
    setShowSettingsSaved(false);
    setSettingsSavedMessage('');
    setSettingsError('');
  };

  const handleRequestSettingsConfirm = () => {
    setShowSettingsSaved(false);
    setSettingsSavedMessage('');
    setSettingsError('');
    const trimmedName = username.trim();
    const trimmedPassword = newPassword.trim();
    const trimmedConfirm = confirmPassword.trim();
    const nameChanged = trimmedName && trimmedName !== profileNameRef.current;
    const passwordChanged = Boolean(trimmedPassword);

    if (!trimmedName) {
      setSettingsError('Username is required.');
      return;
    }

    if (passwordChanged) {
      if (!currentPassword) {
        setSettingsError('Enter your current password to set a new one.');
        return;
      }
      const strength = validatePasswordStrength(trimmedPassword);
      if (!strength.ok) {
        setSettingsError(strength.message);
        return;
      }
      if (trimmedPassword === currentPassword.trim()) {
        setSettingsError('New password must be different from your current password.');
        return;
      }
      if (!trimmedConfirm) {
        setSettingsError('Please confirm your new password.');
        return;
      }
      if (trimmedPassword !== trimmedConfirm) {
        setSettingsError('Confirm password must match the new password.');
        return;
      }
    }

    if (!nameChanged && !passwordChanged) {
      setSettingsError('No changes to save.');
      return;
    }

    setShowSettingsConfirm(true);
  };

  return (
    <>
    <ShellProvider>
    <div className="app-shell min-h-screen overflow-x-hidden bg-secondary font-body text-primary">
      <a
        href="#admin-main"
        className="sr-only focus:not-sr-only focus:fixed focus:top-3 focus:left-3 focus:z-[90] focus:rounded-lg focus:bg-primary focus:px-3 focus:py-2 focus:text-sm focus:font-semibold focus:text-primary focus:shadow-lg focus:ring-2 focus:ring-brand"
      >
        Skip to main content
      </a>
      <Toast
        open={Boolean(toast)}
        tone={toast?.tone || 'success'}
        title={toast?.title}
        description={toast?.description}
        onClose={() => setToast(null)}
      />
      <AppSidebar
        currentView={currentView}
        adminName={adminName}
        adminRole={adminRole}
        unreadReports={unreadReports}
        onNavigate={navigateToView}
        onOpenReports={handleOpenReports}
        onSignOut={() => setShowSignOutConfirm(true)}
      />

      <main id="admin-main" tabIndex={-1} className="min-h-screen min-w-0 outline-none lg:ml-60">
        <Suspense fallback={<ViewFallback />}>
        {currentView === 'dashboard' && (
          <DashboardView
            adminName={adminName}
            counterfeitIncidents={counterfeitIncidents}
            dataError={reportsError}
            onExport={handleDashboardExport}
            onNavigateFilter={navigateDashboardFilter}
            onNotificationsClick={handleOpenReports}
            onOpenIncident={openIncidentFromDashboard}
            onOpenIncidents={() => navigateToView('counterfeit')}
            onOpenReport={openReportFromDashboard}
            onOpenReports={handleOpenReports}
            onPrintDossier={requestPrintDossier}
            onRetry={() => setReportsReloadKey((k) => k + 1)}
            onGoToSettings={() => navigateToView('settings')}
            reports={reports}
            reportsLoading={reportsLoading}
            unreadCount={unreadReports}
          />
        )}

        {currentView === 'counterfeit' && (
          <CounterfeitReportsView
            dataError={counterfeitError}
            incidents={counterfeitIncidents}
            incidentsLoading={counterfeitLoading}
            initialCaseId={pendingCaseFocus?.id ?? null}
            initialCaseNumber={pendingCaseFocus?.case_number ?? null}
            initialStatusFilter={pendingCounterfeitFilters?.statusFilter ?? null}
            initialBarangayFilter={pendingCounterfeitFilters?.barangayFilter ?? null}
            initialDenomFilter={pendingCounterfeitFilters?.denomFilter ?? null}
            initialVenueFilter={pendingCounterfeitFilters?.venueFilter ?? null}
            onCaseFocusConsumed={() => setPendingCaseFocus(null)}
            onFiltersConsumed={() => setPendingCounterfeitFilters(null)}
            onGoToSettings={() => navigateToView('settings')}
            onNotificationsClick={handleOpenReports}
            onPrintDossier={requestPrintDossier}
            onRefresh={async (mappedRows) => {
              if (Array.isArray(mappedRows)) {
                setCounterfeitIncidents(mappedRows);
                setCounterfeitUsedMock(false);
                setCounterfeitError('');
                return;
              }
              setCounterfeitLoading(true);
              const { rows, error, rawError } = await loadCounterfeitReports();
              if (error) {
                setCounterfeitIncidents([]);
                setCounterfeitUsedMock(false);
                setCounterfeitError(error);
                logError('load_cases_failed', rawError || error);
              } else {
                setCounterfeitIncidents(rows);
                setCounterfeitUsedMock(false);
                setCounterfeitError('');
              }
              setCounterfeitLoading(false);
            }}
            onSaveDocket={handleSaveDocket}
            usedMockData={counterfeitUsedMock}
          />
        )}

        {currentView === 'activity' && (
          <ActivityView
            activityInsertError={activityInsertError}
            activityLoading={activityLoading}
            activityLogs={activityLogs}
            adminName={adminName}
            adminRole={adminRole}
            dataError={activityError}
            onNotificationsClick={handleOpenReports}
            onExport={handleExport}
            onGoToSettings={() => navigateToView('settings')}
            onRetry={() => setActivityReloadKey((k) => k + 1)}
            unreadCount={unreadReports}
          />
        )}

        {currentView === 'reports' && (
          <ReportsView
            dataError={reportsError}
            expandedReportId={expandedReportId}
            filteredReports={filteredReports}
            onExport={handleExport}
            onNotificationsClick={handleOpenReports}
            onRefresh={() => setReportsReloadKey((key) => key + 1)}
            onReportCategoryChange={setReportCategory}
            onReportSentimentChange={setReportSentiment}
            onReportSortChange={setReportSort}
            onGoToSettings={() => navigateToView('settings')}
            onToggleReportDetails={toggleReportDetails}
            onViewUser={(name) => setSelectedUser(name)}
            reportCategories={reportCategories}
            reportCategory={reportCategory}
            reportSentiment={reportSentiment}
            reportSort={reportSort}
            reportsLoading={reportsLoading}
            totalReports={totalReports}
            unreadCount={unreadReports}
          />
        )}

        {currentView === 'release' && <AppReleaseView />}

        {currentView === 'settings' && (
          <SettingsView
            confirmPassword={confirmPassword}
            currentPassword={currentPassword}
            newPassword={newPassword}
            onCurrentPasswordChange={setCurrentPassword}
            onCancelConfirm={() => setShowSettingsConfirm(false)}
            onConfirmPasswordChange={setConfirmPassword}
            onConfirmSave={handleConfirmSave}
            onDiscard={handleDiscardSettings}
            onNewPasswordChange={setNewPassword}
            onRequestConfirm={handleRequestSettingsConfirm}
            onGoToSettings={() => navigateToView('settings')}
            onUsernameChange={setUsername}
            settingsError={settingsError}
            showSettingsConfirm={showSettingsConfirm}
            showSettingsSaved={showSettingsSaved}
            settingsSavedMessage={settingsSavedMessage}
            username={username}
          />
        )}
        </Suspense>
      </main>

      {selectedUser && (
        <UserDetailPanel
          userName={selectedUser}
          reports={reports}
          onClose={() => setSelectedUser(null)}
        />
      )}

      <ConfirmDialog
        isOpen={showSignOutConfirm}
        title="Sign out?"
        description="You will need to sign in again to continue."
        cancelLabel="Cancel"
        confirmLabel="Sign Out"
        confirmColor="primary-destructive"
        onCancel={() => setShowSignOutConfirm(false)}
        onConfirm={() => {
          setShowSignOutConfirm(false);
          handleSignOut();
        }}
      />
    </div>
    </ShellProvider>

    <Suspense fallback={null}>
      <PrintExecutiveMasterlist
        incidents={printDossier.incidents}
        feedback={printDossier.feedback}
        includePatternSummary={printDossier.includePatternSummary !== false}
        preparedBy={printDossier.meta?.preparedBy || adminName || 'PDAO Digital Services Unit'}
        meta={printDossier.meta}
      />
    </Suspense>
    </>
  );
}