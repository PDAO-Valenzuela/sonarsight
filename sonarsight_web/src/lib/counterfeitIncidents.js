import { supabase } from './supabaseClient';
import { describeError } from './describeError';

export const STATUS_PENDING = 'Pending';
export const STATUS_IN_REVIEW = 'In Review';
export const STATUS_CLOSED = 'Closed';
export const STATUS_REVIEW = STATUS_PENDING;
export const STATUS_INSPECTION = STATUS_IN_REVIEW;
export const STATUS_FIELD = STATUS_IN_REVIEW;
export const STATUS_TECHNICAL = STATUS_IN_REVIEW;
export const STATUS_TRIAGE = STATUS_PENDING;
export const STATUS_SURRENDERED = STATUS_CLOSED;

export const FINDING_COUNTERFEIT = 'Confirmed Counterfeit';
export const FINDING_GENUINE = 'Verified Genuine';
export const FINDING_UNRESOLVED = 'Unresolved / Unverified';
export const STATUS_FAKE = FINDING_COUNTERFEIT;
export const STATUS_GENUINE = FINDING_GENUINE;
export const STATUS_UNRESOLVED = FINDING_UNRESOLVED;

export const INCIDENT_STATUSES = [
  STATUS_PENDING,
  STATUS_IN_REVIEW,
  STATUS_CLOSED,
];

export const CASE_RIBBON_STAGES = INCIDENT_STATUSES;

export const FINDING_OPTIONS = [
  FINDING_COUNTERFEIT,
  FINDING_GENUINE,
  FINDING_UNRESOLVED,
];

export const STATUS_FILTERS = [
  { value: 'all', label: 'All Statuses' },
  { value: 'open', label: 'Pending & In Review' },
  { value: 'flagged', label: 'In Review & Closed' },
  { value: STATUS_PENDING, label: 'Pending' },
  { value: STATUS_IN_REVIEW, label: 'In Review' },
  { value: STATUS_CLOSED, label: 'Closed' },
];

export const CASE_STAGES = INCIDENT_STATUSES.map((status, index) => ({
  id: index + 1,
  label: status,
  status,
}));

export const VALENZUELA_BARANGAYS = [
  'Arkong Bato', 'Bagbaguin', 'Balangkas', 'Bignay', 'Bisig',
  'Canumay East', 'Canumay West', 'Coloong', 'Dalandanan', 'Gen. T. de Leon',
  'Isla', 'Karuhatan', 'Lawang Bato', 'Lingunan', 'Mabolo',
  'Malanday', 'Malinta', 'Mapulang Lupa', 'Marulas', 'Maysan',
  'Palasan', 'Parada', 'Pariancillo Villa', 'Paso de Blas', 'Pasolo',
  'Poblacion', 'Polo', 'Punturin', 'Rincon', 'Tagalag',
  'Ugong', 'Veinte Reales', 'Wawang Pulo',
];

export const VENUE_TYPES = ['Palengke', 'Tindahan', 'Mall', 'Transport', 'Bahay', 'Iba pa'];

export const DENOM_BADGE = {
  20: 'bg-orange-100 text-orange-800 dark:bg-orange-900/40 dark:text-orange-200',
  50: 'bg-red-100 text-red-800 dark:bg-red-900/40 dark:text-red-200',
  100: 'bg-violet-100 text-violet-800 dark:bg-violet-900/40 dark:text-violet-200',
  200: 'bg-green-100 text-green-800 dark:bg-green-900/40 dark:text-green-200',
  500: 'bg-yellow-100 text-yellow-800 dark:bg-yellow-900/40 dark:text-yellow-200',
  1000: 'bg-blue-100 text-blue-800 dark:bg-blue-900/40 dark:text-blue-200',
};

export const STATUS_STYLE = {
  [STATUS_PENDING]: 'bg-amber-100 text-amber-900 ring-1 ring-inset ring-amber-300 dark:bg-amber-900/40 dark:text-amber-100',
  [STATUS_IN_REVIEW]: 'bg-blue-100 text-blue-800 ring-1 ring-inset ring-blue-300 dark:bg-blue-900/40 dark:text-blue-100',
  [STATUS_CLOSED]: 'bg-emerald-100 text-emerald-900 ring-1 ring-inset ring-emerald-300 dark:bg-emerald-900/40 dark:text-emerald-100',
};

export const FINDING_STYLE = {
  [FINDING_COUNTERFEIT]: 'bg-rose-50 text-rose-800 border border-rose-200',
  [FINDING_GENUINE]: 'bg-slate-100 text-slate-700 border border-slate-200',
  [FINDING_UNRESOLVED]: 'bg-slate-100 text-slate-600 border border-slate-200',
};

export const formatPeso = (value) => {
  const amount = Number(value);
  if (!Number.isFinite(amount)) return String(value || '—');
  return `₱${amount.toLocaleString('en-PH')}`;
};

export const isCoinInstrument = (value, instrumentType) => {
  if (instrumentType === 'coin') return true;
  if (instrumentType === 'note' || instrumentType === 'banknote') return false;
  const amount = Number(value);
  return [1, 5, 10].includes(amount);
};

export const DENOMINATION_CATALOG = [
  { value: 1000, instrumentType: 'note' },
  { value: 500, instrumentType: 'note' },
  { value: 200, instrumentType: 'note' },
  { value: 100, instrumentType: 'note' },
  { value: 50, instrumentType: 'note' },
  { value: 20, instrumentType: 'note' },
  { value: 20, instrumentType: 'coin' },
  { value: 10, instrumentType: 'coin' },
  { value: 5, instrumentType: 'coin' },
  { value: 1, instrumentType: 'coin' },
];

/** Returns a display label, or null when amount is missing/invalid (never a bare "—"). */
export const formatDenominationLabel = (value, instrumentType, { allowUnspecified = false } = {}) => {
  const amount = Number(value);
  if (!Number.isFinite(amount) || amount <= 0) {
    return allowUnspecified ? 'Unspecified Denomination' : null;
  }
  return `${formatPeso(amount)} ${isCoinInstrument(amount, instrumentType) ? 'Coin' : 'Bill'}`;
};

const parseMaybeJson = (value) => {
  if (Array.isArray(value) || (value && typeof value === 'object')) return value;
  if (typeof value !== 'string') return null;
  const raw = value.trim();
  if (!raw.startsWith('[') && !raw.startsWith('{')) return null;
  try {
    return JSON.parse(raw);
  } catch {
    return null;
  }
};

export const parseItemsTag = (rawReason) => {
  const itemsMatch = String(rawReason || '').match(/\[Items:\s*([^\]]+)\]/i);
  if (!itemsMatch?.[1]) return [];
  return itemsMatch[1]
    .split(',')
    .map((itemStr) => {
      const [d, q] = itemStr.trim().split('x');
      const denomination = parseInt(d, 10);
      const count = parseInt(q, 10) || 1;
      if (!Number.isFinite(denomination) || denomination <= 0) return null;
      return {
        denomination,
        count,
        quantity: count,
        instrument_type: resolveInstrumentType({}, denomination),
      };
    })
    .filter(Boolean);
};

export const normalizeItems = (row = {}, docket = {}) => {
  const parsedRow = parseMaybeJson(row.items);
  const source = [docket.items, parsedRow, row.line_items].find((list) => Array.isArray(list) && list.length);
  const tagged = parseItemsTag(row.suspected_reason || row.sensory_anomaly || row.reason || row.notes);
  if (tagged.length > 1 || (tagged.length && !source)) {
    return tagged;
  }
  if (source) {
    return source.map((item) => {
      const denomination = Number(item.denomination ?? item.value ?? item.amount ?? 0);
      const instrument_type = item.instrument_type || item.instrumentType || resolveInstrumentType(item, denomination);
      return {
        denomination,
        instrument_type,
        quantity: Math.max(1, Number(item.quantity) || 1),
      };
    });
  }
  const denomination = Number(row.denomination ?? row.bill_value ?? row.amount ?? 0);
  return [{
    denomination,
    instrument_type: resolveInstrumentType(row, denomination),
    quantity: Math.max(1, Number(row.quantity) || 1),
  }];
};

export const itemsQuantity = (items = []) => items.reduce((sum, item) => sum + (Number(item.quantity) || 1), 0);

export const formatItemLabel = (item) => {
  const qty = Number(item.quantity) || 1;
  const label = formatDenominationLabel(item.denomination, item.instrument_type, { allowUnspecified: true });
  return `${qty}× ${label}`;
};

export const formatItemsLine = (items = []) => {
  const list = (items || []).filter((item) => {
    const amount = Number(item?.denomination ?? item?.value ?? item?.amount);
    return Number.isFinite(amount) && amount > 0;
  });
  return list.length ? list.map(formatItemLabel).join(', ') : 'Unspecified Denomination';
};

/** Collect valid denomination labels + quantities for one incident row. */
export const collectDenominationEntries = (row = {}) => {
  const entries = [];
  const push = (denomination, instrumentType, quantity = 1) => {
    const label = formatDenominationLabel(denomination, instrumentType);
    if (!label) return;
    entries.push({ label, quantity: Math.max(1, Number(quantity) || 1) });
  };

  const items = Array.isArray(row.items) ? row.items : [];
  items.forEach((item) => {
    push(
      item.denomination ?? item.value ?? item.amount,
      item.instrument_type || item.instrumentType,
      item.quantity ?? item.count
    );
  });

  if (!entries.length) {
    parseItemsTag(row.suspected_reason || row.sensory_anomaly || row.reason || '').forEach((item) => {
      push(item.denomination, item.instrument_type, item.quantity);
    });
  }

  if (!entries.length) {
    push(row.denomination ?? row.bill_value ?? row.amount, row.instrument_type, 1);
  }

  if (!entries.length) {
    normalizeItems(row).forEach((item) => {
      push(item.denomination, item.instrument_type, item.quantity);
    });
  }

  return entries;
};

export const itemMatchesFilter = (items, amount, kind) => (
  (items || []).some((item) => String(item.denomination) === String(amount) && item.instrument_type === kind)
);

export const normalizePhotos = (row = {}, docket = {}) => {
  const fromDocket = Array.isArray(docket.photos) ? docket.photos : [];
  if (fromDocket.length) {
    return fromDocket.map((photo, idx) => (
      typeof photo === 'string'
        ? { id: `photo-${idx}`, url: photo, caption: '' }
        : { id: photo.id || `photo-${idx}`, url: photo.url || '', caption: photo.caption || '' }
    )).filter((photo) => photo.url);
  }
  const parsed = parseMaybeJson(row.bill_photo_url || row.photo_url);
  if (Array.isArray(parsed)) {
    return parsed.map((photo, idx) => (
      typeof photo === 'string'
        ? { id: `photo-${idx}`, url: photo, caption: '' }
        : { id: photo.id || `photo-${idx}`, url: photo.url || '', caption: photo.caption || '' }
    )).filter((photo) => photo.url);
  }
  const single = row.bill_photo_url || row.photo_url || '';
  if (typeof single === 'string' && (single.startsWith('data:image') || single.startsWith('http'))) {
    return [{ id: 'photo-0', url: single, caption: '' }];
  }
  return [];
};

export const reportingPeriod = (rows = []) => {
  const dates = rows.map((row) => new Date(row.created_at)).filter((d) => !Number.isNaN(d.getTime()));
  if (!dates.length) {
    const now = new Date();
    return { start: formatDateTime(now.toISOString()).date, end: formatDateTime(now.toISOString()).date };
  }
  const min = new Date(Math.min(...dates));
  const max = new Date(Math.max(...dates));
  return { start: formatDateTime(min.toISOString()).date, end: formatDateTime(max.toISOString()).date };
};

const manilaDateTimeFormat = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Manila',
  month: 'short',
  day: 'numeric',
  year: 'numeric',
  hour: 'numeric',
  minute: '2-digit',
  hour12: true,
});

const manilaTimeOnlyFormat = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Manila',
  hour: 'numeric',
  minute: '2-digit',
  hour12: true,
});

const parseIncidentTimestamp = (isoString) => {
  if (!isoString) return new Date(NaN);
  const raw = String(isoString).trim();
  if (!raw) return new Date(NaN);
  const hasOffset = /[zZ]$/.test(raw) || /[+-]\d{2}:?\d{2}$/.test(raw);
  return new Date(hasOffset ? raw : `${raw}Z`);
};

export const formatDateTime = (isoString) => {
  if (!isoString) return { date: 'Unknown', time: '—' };
  const date = parseIncidentTimestamp(isoString);
  if (Number.isNaN(date.getTime())) return { date: 'Unknown', time: '—' };
  const stamp = manilaDateTimeFormat.format(date);
  const parts = stamp.split(', ');
  const datePart = parts.length >= 2 ? `${parts[0]}, ${parts[1]}` : stamp;
  const timePart = parts.length >= 3 ? parts.slice(2).join(', ') : manilaTimeOnlyFormat.format(date);
  return { date: datePart, time: timePart };
};

export const inferFinding = (value, docket = {}, row = {}) => {
  if (docket.finding) return docket.finding;
  if (row.finding) return row.finding;
  const raw = (value || '').trim().toLowerCase();
  if (raw.includes('genuine') || raw.includes('misunderstand')) return FINDING_GENUINE;
  if (raw.includes('unresolv') || raw.includes('unlocat')) return FINDING_UNRESOLVED;
  if (raw.includes('confirmed') || raw.includes('fake') || raw.includes('counterfeit') || raw.includes('surrender') || raw.includes('endors')) {
    return FINDING_COUNTERFEIT;
  }
  if (row.transmittal_slip) return FINDING_COUNTERFEIT;
  return '';
};

export const findingShortLabel = (finding) => {
  if (finding === FINDING_COUNTERFEIT) return 'Counterfeit';
  if (finding === FINDING_GENUINE) return 'Genuine';
  if (finding === FINDING_UNRESOLVED) return 'Unresolved';
  return '';
};

export const displayStatusLabel = (row) => {
  const status = row?.status || STATUS_PENDING;
  if (status !== STATUS_CLOSED) return status;
  const short = findingShortLabel(row?.finding);
  return short ? `Closed (${short})` : 'Closed';
};

/** Executive PDF register: combined status and verification finding. */
export const formatPrintStatusFinding = (row) => {
  const status = row?.status || STATUS_PENDING;
  const docket = parseCaseDocket(row?.investigation_findings || '');
  const finding = row?.finding || inferFinding(row?.status, docket, row);
  if (finding === FINDING_COUNTERFEIT) return `${FINDING_COUNTERFEIT} • BSP Guidelines`;
  if (finding === FINDING_GENUINE) return `${status} • Verified Authentic`;
  if (finding === FINDING_UNRESOLVED) return `${status} • Unresolved / Unverified`;
  if (status === STATUS_IN_REVIEW) return `${status} • Awaiting Field Inspection`;
  if (status === STATUS_PENDING) return `${status} • Pending Verification`;
  return status;
};

export const formatPrintAssignedOfficer = (row) => {
  const officer = String(row?.assigned_officer || '').trim();
  return officer || 'PDAO Intake';
};

export const formatPrintVenueBarangay = (row) => {
  const venue = normalizeVenue(row?.venue_type);
  const barangay = row?.barangay || '—';
  return `${venue} · ${barangay}`;
};

export const normalizeStatus = (value) => {
  const raw = (value || '').trim().toLowerCase();
  if (
    raw === 'in review'
    || raw === 'in_review'
    || raw.includes('in review')
    || raw.includes('inspect')
    || raw.includes('field')
    || raw.includes('under review')
  ) {
    return STATUS_IN_REVIEW;
  }
  if (raw === 'pending' || raw.includes('for verification') || raw.includes('triage')) return STATUS_PENDING;
  if (
    raw.includes('closed')
    || raw.includes('genuine')
    || raw.includes('surrender')
    || raw.includes('endors')
    || raw.includes('unresolv')
    || raw.includes('unlocat')
    || raw.includes('confirmed')
    || (raw.includes('counterfeit') && !raw.includes('report'))
    || raw.includes('fake')
  ) return STATUS_CLOSED;
  if (raw.includes('review')) return STATUS_IN_REVIEW;
  return STATUS_PENDING;
};

export const resolveInstrumentType = (row, denomination) => {
  const explicit = (row?.instrument_type || row?.currency_kind || '').toLowerCase();
  if (explicit === 'coin') return 'coin';
  if (explicit === 'note' || explicit === 'banknote') return 'note';
  if (row?.is_coin === true) return 'coin';
  const amount = Number(denomination);
  if ([1, 5, 10].includes(amount)) return 'coin';
  if ([50, 100, 200, 500, 1000].includes(amount)) return 'note';
  return amount === 20 ? 'note' : 'note';
};

export const isResolvedStatus = (status) => status === STATUS_CLOSED;

export const nextIncidentStage = (status) => {
  if (status === STATUS_PENDING) return STATUS_IN_REVIEW;
  if (status === STATUS_IN_REVIEW) return STATUS_CLOSED;
  return null;
};

export const canPrintTransmittal = (status) => (
  status === STATUS_IN_REVIEW || status === STATUS_CLOSED
);

const mapNote = (note, idx) => ({
  id: note.id || `note-${idx}`,
  text: note.text || String(note),
  created_at: note.created_at || new Date().toISOString(),
  author: note.author || 'Intake Officer',
});

export const parseCaseDocket = (value) => {
  const raw = (value || '').trim();
  if (!raw) return { notes: [], timeline: [], assessment: '', finding: '', items: [], photos: [] };
  if (raw.startsWith('[') || raw.startsWith('{')) {
    try {
      const parsed = JSON.parse(raw);
      if (Array.isArray(parsed)) {
        return { notes: parsed.map(mapNote), timeline: [], assessment: '', finding: '', items: [], photos: [] };
      }
      if (parsed && typeof parsed === 'object') {
        const notes = Array.isArray(parsed.notes) ? parsed.notes.map(mapNote) : [];
        const timeline = Array.isArray(parsed.timeline) ? parsed.timeline : [];
        return {
          notes,
          timeline,
          assessment: parsed.assessment || '',
          finding: parsed.finding || '',
          items: Array.isArray(parsed.items) ? parsed.items : [],
          photos: Array.isArray(parsed.photos) ? parsed.photos : [],
        };
      }
    } catch {
      /* fall through */
    }
  }
  return {
    notes: [{ id: 'note-legacy', text: raw, created_at: new Date().toISOString(), author: 'Intake Officer' }],
    timeline: [],
    assessment: raw,
    finding: '',
    items: [],
    photos: [],
  };
};

export const parseFieldNotes = (value) => parseCaseDocket(value).notes;

export const serializeCaseDocket = ({
  notes = [],
  timeline = [],
  assessment = '',
  finding = '',
  items = [],
  photos = [],
}) => JSON.stringify({ notes, timeline, assessment, finding, items, photos });

export const serializeFieldNotes = (notes) => serializeCaseDocket({ notes });

export const notesToPlainText = (value) => {
  const notes = parseFieldNotes(value);
  return notes.map((note) => note.text).filter(Boolean).join('\n');
};

export const buildTimeline = (incident) => {
  const docket = parseCaseDocket(incident?.investigation_findings);
  const events = [
    {
      id: 'logged',
      label: 'Incident Logged',
      at: incident?.created_at,
      detail: 'Community signal received by PDAO intake.',
    },
    ...docket.timeline,
  ];
  if (incident?.assigned_officer) {
    events.push({
      id: 'assigned',
      label: 'Officer Assigned',
      at: incident?.status_updated_at || incident?.created_at,
      detail: incident.assigned_officer,
    });
  }
  if (incident?.transmittal_slip || incident?.finding === FINDING_COUNTERFEIT) {
    events.push({
      id: 'transmitted',
      label: 'Transmitted',
      at: incident?.status_updated_at || incident?.created_at,
      detail: incident?.transmittal_slip || 'Surrendered to BSP / depository bank',
    });
  }
  const seen = new Set();
  return events
    .filter((event) => {
      const key = `${event.id}|${event.label}|${event.at}`;
      if (seen.has(key)) return false;
      seen.add(key);
      return true;
    })
    .sort((a, b) => new Date(a.at || 0) - new Date(b.at || 0));
};

export const stageFromStatus = (status) => {
  const idx = INCIDENT_STATUSES.indexOf(status);
  return idx >= 0 ? idx + 1 : 1;
};

export const venueFromSuspectedReason = (value) => {
  const raw = String(value || '');
  const tagged = raw.match(/\[Venue:\s*([^\]]+)\]/i);
  if (tagged?.[1]) return tagged[1].trim();
  const match = raw.match(/^\[([^\]]+)\]/);
  const first = (match?.[1] || '').trim();
  if (!first || /^(anonymous|mode:|callback:|assistance)/i.test(first)) return '';
  return first.replace(/^Venue:\s*/i, '').trim();
};

const parseCallbackTag = (rawReason) => {
  const callbackMatch = String(rawReason || '').match(/\[Callback:\s*([^\]]+)\]/i);
  if (!callbackMatch?.[1]) return { reporter_name: '', contact_phone: '' };
  const inner = callbackMatch[1].trim();
  if (!inner || /^n\/a$/i.test(inner)) return { reporter_name: '', contact_phone: '' };
  const dash = inner.split(/\s+-\s+/);
  if (dash.length >= 2) {
    return {
      reporter_name: dash[0].trim(),
      contact_phone: dash.slice(1).join(' - ').trim(),
    };
  }
  const nameMatch = inner.match(/Name:\s*([^,\]]+)/i);
  const phoneMatch = inner.match(/Phone:\s*([^,\]]+)/i);
  return {
    reporter_name: (nameMatch?.[1] || '').trim(),
    contact_phone: (phoneMatch?.[1] || inner).trim(),
  };
};

export const stripNarrativeTags = (rawReason) => {
  const raw = String(rawReason || '');
  return raw
    .replace(/\[(Venue|Mode|Callback|Items|Vision|Place|When|Photo|Correction of|Updated):[^\]]+\]/gi, '')
    .replace(/\[ANONYMOUS\]/gi, '')
    .replace(/\[ASSISTANCE REQUESTED[^\]]*\]/gi, '')
    .replace(/Narrative:\s*/i, '')
    .replace(/\s+/g, ' ')
    .trim();
};

const parseVisionTag = (rawReason) => {
  const match = String(rawReason || '').match(/\[Vision:\s*([^\]]+)\]/i);
  if (!match?.[1]) return '';
  const value = match[1].trim();
  if (!value || /^n\/a$/i.test(value) || /^not provided$/i.test(value)) return '';
  const lower = value.toLowerCase();
  if (lower.includes('total') || lower === 'blind') return 'Totally Blind';
  if (lower.includes('partial') || lower.includes('low vision')) return 'Low Vision';
  if (lower.includes('prefer') || lower.includes('undisclosed')) return 'Prefer not to say';
  return value;
};

export const VENUE_BUCKET_LABELS = {
  PALENGKE: 'Palengke / Wet Market',
  RETAIL: 'Tindahan / Retail',
  TRANSPORT: 'Public Transport',
  OTHER: 'Other / Unspecified',
};

const UNSPECIFIED_VENUE_PATTERN = /^(not specified|n\/a|none|unknown|no venue|walang lugar|not provided)$/i;

const VENUE_TAGLISH_PREFIXES = [
  /^at the\s+/i,
  /^near\s+/i,
  /^doon sa\s+/i,
  /^sa may\s+/i,
  /^sa\s+/i,
];

const VENUE_SYNONYM_MAP = {
  [VENUE_BUCKET_LABELS.PALENGKE]: [
    'palengke', 'palenke', 'talipapa', 'market', 'wet market', 'pamilihan', 'bagsakan', 'bilihan',
  ],
  [VENUE_BUCKET_LABELS.RETAIL]: [
    'tindahan', 'tnda', 'sari-sari', 'sarisari', 'store', 'grocery', 'convenience', 'kiosk', 'bakery', 'shop', 'retail',
    'mall', 'supermarket', 'supermart', 'botika', 'pharmacy',
  ],
  [VENUE_BUCKET_LABELS.TRANSPORT]: [
    'transport', 'transpo', 'jeep', 'jeepney', 'dyip', 'tricycle', 'trike', 'tryk', 'bus', 'terminal', 'sakayan', 'fx', 'taxi', 'e-trike',
  ],
  [VENUE_BUCKET_LABELS.OTHER]: [
    'bahay', 'tahanan', 'house', 'home', 'simbahan', 'church', 'opisina', 'office',
    'eskwelahan', 'eskwela', 'school', 'bangko', 'bank', 'atm', 'iba pa', 'other',
  ],
};

const LEGACY_VENUE_ALIASES = {
  palengke: VENUE_BUCKET_LABELS.PALENGKE,
  retail: VENUE_BUCKET_LABELS.RETAIL,
  tindahan: VENUE_BUCKET_LABELS.RETAIL,
  mall: VENUE_BUCKET_LABELS.RETAIL,
  transport: VENUE_BUCKET_LABELS.TRANSPORT,
  bahay: VENUE_BUCKET_LABELS.OTHER,
  'iba pa': VENUE_BUCKET_LABELS.OTHER,
  other: VENUE_BUCKET_LABELS.OTHER,
};

const levenshteinDistance = (a, b) => {
  const left = String(a || '');
  const right = String(b || '');
  if (left === right) return 0;
  if (!left.length) return right.length;
  if (!right.length) return left.length;
  const matrix = Array.from({ length: left.length + 1 }, () => new Array(right.length + 1).fill(0));
  for (let i = 0; i <= left.length; i += 1) matrix[i][0] = i;
  for (let j = 0; j <= right.length; j += 1) matrix[0][j] = j;
  for (let i = 1; i <= left.length; i += 1) {
    for (let j = 1; j <= right.length; j += 1) {
      const cost = left[i - 1] === right[j - 1] ? 0 : 1;
      matrix[i][j] = Math.min(
        matrix[i - 1][j] + 1,
        matrix[i][j - 1] + 1,
        matrix[i - 1][j - 1] + cost,
      );
    }
  }
  return matrix[left.length][right.length];
};

const stripVenuePrefixes = (value) => {
  let text = String(value || '').trim().toLowerCase();
  let changed = true;
  while (changed) {
    changed = false;
    VENUE_TAGLISH_PREFIXES.forEach((pattern) => {
      if (pattern.test(text)) {
        text = text.replace(pattern, '').trim();
        changed = true;
      }
    });
  }
  return text;
};

const fuzzySynonymMatch = (text, synonym) => {
  const token = String(text || '').trim().toLowerCase();
  const target = String(synonym || '').trim().toLowerCase();
  if (!token || !target) return false;
  if (token === target || token.includes(target) || target.includes(token)) return true;
  const compactToken = token.replace(/[\s-]+/g, '');
  const compactTarget = target.replace(/[\s-]+/g, '');
  if (compactToken === compactTarget || compactToken.includes(compactTarget) || compactTarget.includes(compactToken)) {
    return true;
  }
  return levenshteinDistance(compactToken, compactTarget) <= 2;
};

/** Taglish-aware venue normalization with fuzzy synonym matching. */
export const normalizeVenue = (venueInput) => {
  const raw = String(venueInput || '').trim();
  if (!raw || UNSPECIFIED_VENUE_PATTERN.test(raw)) return VENUE_BUCKET_LABELS.OTHER;
  const exactBucket = Object.values(VENUE_BUCKET_LABELS).find(
    (label) => label.toLowerCase() === raw.toLowerCase(),
  );
  if (exactBucket) return exactBucket;
  const cleaned = stripVenuePrefixes(raw);
  if (LEGACY_VENUE_ALIASES[cleaned]) return LEGACY_VENUE_ALIASES[cleaned];
  const tokens = cleaned.split(/[\s,/\-–—]+/).filter(Boolean);
  const bucketEntries = Object.entries(VENUE_SYNONYM_MAP);
  for (let i = 0; i < bucketEntries.length; i += 1) {
    const [bucket, synonyms] = bucketEntries[i];
    for (let j = 0; j < synonyms.length; j += 1) {
      const synonym = synonyms[j];
      if (fuzzySynonymMatch(cleaned, synonym)) return bucket;
      for (let k = 0; k < tokens.length; k += 1) {
        if (fuzzySynonymMatch(tokens[k], synonym)) return bucket;
      }
    }
  }
  return VENUE_BUCKET_LABELS.OTHER;
};

const displayIntakeVenue = (raw) => {
  const text = String(raw || '').trim();
  if (!text) return VENUE_BUCKET_LABELS.OTHER;
  const exact = VENUE_TYPES.find((label) => label.toLowerCase() === text.toLowerCase());
  return exact || normalizeVenue(text);
};

/** Unified piece count for a single incident row (used across all aggregations). */
export const countIncidentPieces = (row = {}) => {
  const items = row.items?.length ? row.items : normalizeItems(row);
  if (!items.length) return 1;
  const pieces = items.reduce((sum, item) => {
    const amount = Number(item.denomination ?? item.value ?? item.amount) || 0;
    if (!Number.isFinite(amount) || amount <= 0) return sum;
    const qty = Math.max(1, Number(item.quantity ?? item.count) || 1);
    return sum + qty;
  }, 0);
  return pieces || 1;
};

/** Sum piece counts across incidents — single source of truth for KPI reconciliation. */
export const sumIncidentPieces = (incidents = []) => (
  (incidents || []).reduce((sum, row) => sum + countIncidentPieces(row), 0)
);

export const generateCaseNumber = (createdAt, index = 1) => {
  const year = createdAt ? new Date(createdAt).getFullYear() : new Date().getFullYear();
  const seq = String(index).padStart(4, '0');
  return `CSR-${year}-VAL-${seq}`;
};

export const mapCounterfeitRow = (row, index = 1) => {
  const denomination = row?.denomination ?? row?.bill_value ?? row?.amount ?? 0;
  const rawDateStr = row?.created_at || '';
  const dateObj = parseIncidentTimestamp(rawDateStr);
  const createdAt = rawDateStr || (Number.isNaN(dateObj.getTime()) ? new Date().toISOString() : dateObj.toISOString());
  const formattedDate = Number.isNaN(dateObj.getTime())
    ? 'Unknown'
    : manilaDateTimeFormat.format(dateObj);
  const investigation_findings = row?.investigation_findings || row?.action_taken || '';
  const docket = parseCaseDocket(investigation_findings);
  const rawReason = String(row?.suspected_reason || row?.sensory_anomaly || row?.reason || row?.notes || '');
  const venueMatch = rawReason.match(/\[Venue:\s*([^\]]+)\]/i);
  const taggedVenue = venueMatch?.[1]?.trim() || '';
  const extractedVenue = (row?.venue_type || row?.venue || '').trim() || taggedVenue;
  const placeMatch = rawReason.match(/\[Place:\s*([^\]]+)\]/i);
  const taggedPlace = placeMatch?.[1]?.trim() || '';
  const extractedPlace = (row?.source_location || row?.location || '').trim() || taggedPlace;
  const whenMatch = rawReason.match(/\[When:\s*([^\]]+)\]/i);
  const taggedWhen = whenMatch?.[1]?.trim() || '';
  const extractedWhen = (row?.incident_when || '').trim() || taggedWhen;
  const photoMatch = rawReason.match(/\[Photo:\s*([^\]]+)\]/i);
  const taggedPhoto = photoMatch?.[1]?.trim() || '';
  const correctionMatch = rawReason.match(/\[Correction of:\s*([^\]]+)\]/i);
  const extractedCorrectionOf = correctionMatch?.[1]?.trim() || '';
  const updatedMatch = rawReason.match(/\[Updated:\s*([^\]]+)\]/i);
  const parsedCallback = parseCallbackTag(rawReason);
  const parsedVision = parseVisionTag(rawReason);
  const taggedItems = parseItemsTag(rawReason);
  const columnDenom = Number(denomination);
  const fallbackItems = normalizeItems({ ...row, denomination }, docket);
  const mergedByKey = new Map();
  const putItem = (item) => {
    const amount = Number(item?.denomination);
    if (!Number.isFinite(amount) || amount <= 0) return;
    const instrument_type = item.instrument_type || resolveInstrumentType({}, amount);
    const quantity = Math.max(1, Number(item.quantity ?? item.count) || 1);
    const key = `${amount}|${instrument_type}`;
    if (mergedByKey.has(key)) return;
    mergedByKey.set(key, {
      denomination: amount,
      count: quantity,
      quantity,
      instrument_type,
    });
  };
  if (Array.isArray(row?.items)) row.items.forEach(putItem);
  taggedItems.forEach(putItem);
  if (Number.isFinite(columnDenom) && columnDenom > 0) {
    putItem({
      denomination: columnDenom,
      quantity: 1,
      instrument_type: resolveInstrumentType(row, columnDenom),
    });
  }
  if (mergedByKey.size === 0) {
    fallbackItems.forEach(putItem);
  }
  const parsedItems = Array.from(mergedByKey.values());
  const cleanTranscript = stripNarrativeTags(rawReason)
    || rawReason.replace(/\[(Venue|Mode|Callback|Items|Vision|Place|When|Photo|Correction of|Updated):[^\]]+\]/gi, '').replace(/Narrative:\s*/i, '').trim();
  return {
    id: row?.id,
    case_number: row?.case_number || generateCaseNumber(createdAt, index),
    created_at: createdAt,
    formatted_date: formattedDate,
    reporter_name: row?.reporter_name || parsedCallback.reporter_name || row?.source_ref || row?.name || '',
    contact_phone: row?.contact_phone || parsedCallback.contact_phone || row?.phone || '',
    is_anonymous: Boolean(row?.is_anonymous),
    vision_type: row?.vision_type || parsedVision || 'Not provided',
    denomination: Number(denomination) || denomination,
    instrument_type: resolveInstrumentType(row, denomination),
    items: parsedItems.length > 0 ? parsedItems : fallbackItems,
    photos: (() => {
      const list = normalizePhotos(row, docket);
      if (taggedPhoto && !list.some((photo) => photo.url === taggedPhoto)) {
        list.unshift({ id: 'intake-photo', url: taggedPhoto, caption: 'Reporter photo' });
      }
      return list;
    })(),
    suspected_reason: (row?.narrative || '').trim() || cleanTranscript || 'Not provided',
    venue_type: displayIntakeVenue(
      extractedVenue
      || venueFromSuspectedReason(rawReason)
      || '',
    ),
    source_location: extractedPlace || 'Not provided',
    when_happened: extractedWhen,
    correction_of: extractedCorrectionOf,
    reporter_updated: Boolean(updatedMatch || extractedCorrectionOf || row?.reporter_updated_at),
    reporter_updated_at: row?.reporter_updated_at || null,
    barangay: (row?.barangay || row?.area || 'Unknown').replace(/^Barangay\s+/i, ''),
    status: normalizeStatus(row?.status),
    finding: inferFinding(row?.status, docket, row),
    assigned_officer: row?.assigned_officer || '',
    investigation_findings,
    transmittal_slip: row?.transmittal_slip || row?.bsp_slip || '',
    bill_photo_url: (row?.bill_photo_url || row?.photo_url || '').trim() || taggedPhoto || '',
    status_updated_at: row?.status_updated_at || row?.updated_at || row?.created_at || null,
    is_mock: Boolean(row?.is_mock),
  };
};

/** @deprecated Use normalizeVenue — kept as alias for existing imports. */
export const normalizeVenueBucket = (venueType) => normalizeVenue(venueType);

/** Venue breakdown by normalized bucket with reconciled piece counts. */
export const buildNormalizedVenueBreakdown = (incidents = [], { includeOther = false } = {}) => {
  const buckets = {
    [VENUE_BUCKET_LABELS.PALENGKE]: 0,
    [VENUE_BUCKET_LABELS.RETAIL]: 0,
    [VENUE_BUCKET_LABELS.TRANSPORT]: 0,
  };
  if (includeOther) buckets[VENUE_BUCKET_LABELS.OTHER] = 0;
  (incidents || []).forEach((row) => {
    const bucket = normalizeVenue(row.venue_type);
    if (!Object.prototype.hasOwnProperty.call(buckets, bucket)) {
      if (includeOther) buckets[VENUE_BUCKET_LABELS.OTHER] += countIncidentPieces(row);
      return;
    }
    buckets[bucket] += countIncidentPieces(row);
  });
  const total = sumIncidentPieces(incidents) || 1;
  return Object.entries(buckets).map(([label, count]) => ({
    label,
    count,
    pct: Math.round((count / total) * 100),
  }));
};

/** Dashboard / PDF venue rows including Other / Unspecified bucket. */
export const buildFullVenueBreakdown = (incidents = []) => (
  buildNormalizedVenueBreakdown(incidents, { includeOther: true })
);

export const summarizeIncidents = (incidents) => {
  const list = incidents || [];
  const total = list.length;
  const assistanceRequested = list.filter((r) => !r.is_anonymous).length;
  const forFieldAction = list.filter((r) => !r.is_anonymous && !isResolvedStatus(r.status)).length;
  const pendingFollowUp = forFieldAction;
  const anonymous = list.filter((r) => r.is_anonymous).length;
  const surrendered = list.filter((r) => r.finding === FINDING_COUNTERFEIT || r.transmittal_slip).length;
  const field = list.filter((r) => r.status === STATUS_IN_REVIEW).length;
  const genuine = list.filter((r) => r.finding === FINDING_GENUINE).length;
  const triage = list.filter((r) => r.status === STATUS_PENDING).length;
  const resolved = list.filter((r) => isResolvedStatus(r.status)).length;
  const denomCounts = list.reduce((acc, row) => {
    const entries = collectDenominationEntries(row);
    if (!entries.length) {
      acc['Unspecified Denomination'] = (acc['Unspecified Denomination'] || 0) + 1;
      return acc;
    }
    entries.forEach(({ label, quantity }) => {
      if (!label || label === '—' || label === '-') return;
      acc[label] = (acc[label] || 0) + quantity;
    });
    return acc;
  }, {});
  const barangayCounts = list.reduce((acc, row) => {
    const key = row.barangay || 'Unknown';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  const venueCounts = list.reduce((acc, row) => {
    const key = row.venue_type || 'Other';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  const normalizedVenueCounts = list.reduce((acc, row) => {
    const key = normalizeVenue(row.venue_type);
    acc[key] = (acc[key] || 0) + countIncidentPieces(row);
    return acc;
  }, {});
  const topVenueEntry = Object.entries(normalizedVenueCounts)
    .sort((a, b) => b[1] - a[1])[0];
  const topVenue = topVenueEntry?.[1] ? topVenueEntry[0] : null;
  const barangayVenues = list.reduce((acc, row) => {
    const key = row.barangay || 'Unknown';
    if (!acc[key]) acc[key] = new Set();
    if (row.venue_type) acc[key].add(row.venue_type);
    return acc;
  }, {});
  const topDenomEntry = Object.entries(denomCounts)
    .filter(([label]) => label && label !== '—' && label !== '-')
    .sort((a, b) => b[1] - a[1])[0];
  const topDenom = topDenomEntry?.[0] || 'Unspecified Denomination';
  return {
    total,
    pending: pendingFollowUp,
    pendingFollowUp,
    assistanceRequested,
    forFieldAction,
    anonymous,
    surrendered,
    field,
    genuine,
    triage,
    verified: field,
    resolved,
    pieces: sumIncidentPieces(list),
    resolutionRate: total ? Math.round((resolved / total) * 100) : 0,
    assistanceRate: total ? Math.round(((total - anonymous) / total) * 100) : 0,
    denomCounts,
    barangayCounts,
    venueCounts,
    normalizedVenueCounts,
    topVenue,
    barangayVenues,
    topDenom,
  };
};

export const isConfirmedFake = (row) => (
  row?.finding === FINDING_COUNTERFEIT || Boolean(row?.transmittal_slip)
);

export const filterIncidentsByDateRange = (rows, preset, customStart = '', customEnd = '') => {
  const list = rows || [];
  if (!preset || preset === 'all') return list;
  const now = new Date();
  let start = null;
  let end = new Date(now);
  end.setHours(23, 59, 59, 999);

  if (preset === '7d') {
    start = new Date(now);
    start.setDate(now.getDate() - 7);
    start.setHours(0, 0, 0, 0);
  } else if (preset === '30d') {
    start = new Date(now);
    start.setDate(now.getDate() - 30);
    start.setHours(0, 0, 0, 0);
  } else if (preset === '90d') {
    start = new Date(now);
    start.setDate(now.getDate() - 90);
    start.setHours(0, 0, 0, 0);
  } else if (preset === 'quarter') {
    const quarter = Math.floor(now.getMonth() / 3);
    start = new Date(now.getFullYear(), quarter * 3, 1);
    end = new Date(now.getFullYear(), quarter * 3 + 3, 0, 23, 59, 59, 999);
  } else if (preset === 'custom') {
    if (customStart) {
      start = new Date(customStart);
      start.setHours(0, 0, 0, 0);
    }
    if (customEnd) {
      end = new Date(customEnd);
      end.setHours(23, 59, 59, 999);
    }
  }

  return list.filter((row) => {
    const at = new Date(row.created_at || row.timestamp || 0);
    if (Number.isNaN(at.getTime())) return false;
    if (start && at < start) return false;
    if (end && at > end) return false;
    return true;
  });
};

export const EXPORT_DATE_PRESET_LABELS = {
  '7d': 'Last 7 Days',
  '30d': 'Last 30 Days',
  '90d': 'Last 90 Days',
  quarter: 'Current Quarter',
  custom: 'Custom Date Range',
  all: 'All Time',
};

export const EXPORT_SCOPE_LABELS = {
  period: 'Active Filter',
  filtered: 'Active Filter',
  all: 'All Records',
};

const exportManilaLongDate = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Manila',
  month: 'long',
  day: 'numeric',
  year: 'numeric',
});

const exportManilaMonthYear = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Manila',
  month: 'long',
  year: 'numeric',
});

/** Resolve inclusive export period bounds (Asia/Manila) for metadata display. */
export const resolveExportPeriodBounds = (preset, customStart = '', customEnd = '', referenceDate = new Date()) => {
  const now = referenceDate instanceof Date ? referenceDate : new Date(referenceDate);
  if (!preset || preset === 'all') return { start: null, end: null };

  let start = null;
  let end = new Date(now);
  end.setHours(23, 59, 59, 999);

  if (preset === '7d') {
    start = new Date(now);
    start.setDate(now.getDate() - 7);
    start.setHours(0, 0, 0, 0);
  } else if (preset === '30d') {
    start = new Date(now);
    start.setDate(now.getDate() - 30);
    start.setHours(0, 0, 0, 0);
  } else if (preset === '90d') {
    start = new Date(now);
    start.setDate(now.getDate() - 90);
    start.setHours(0, 0, 0, 0);
  } else if (preset === 'quarter') {
    const quarter = Math.floor(now.getMonth() / 3);
    start = new Date(now.getFullYear(), quarter * 3, 1);
    end = new Date(now.getFullYear(), quarter * 3 + 3, 0, 23, 59, 59, 999);
  } else if (preset === 'custom') {
    if (customStart) {
      start = new Date(customStart);
      start.setHours(0, 0, 0, 0);
    }
    if (customEnd) {
      end = new Date(customEnd);
      end.setHours(23, 59, 59, 999);
    }
  }

  return { start, end };
};

/** Human-readable export period for PDF metadata (independent of row min/max dates). */
export const formatExportPeriodRange = (preset, customStart = '', customEnd = '', referenceDate = new Date()) => {
  if (!preset || preset === 'all') return 'All Time';

  const { start, end } = resolveExportPeriodBounds(preset, customStart, customEnd, referenceDate);
  if (!start || !end || Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) {
    if (preset === 'custom' && (customStart || customEnd)) {
      const s = customStart ? exportManilaLongDate.format(new Date(customStart)) : '—';
      const e = customEnd ? exportManilaLongDate.format(new Date(customEnd)) : '—';
      return `${s} – ${e}`;
    }
    return EXPORT_DATE_PRESET_LABELS[preset] || preset;
  }

  const sameYear = start.getFullYear() === end.getFullYear();
  const sameMonth = sameYear && start.getMonth() === end.getMonth();
  if (sameMonth) {
    const monthPart = exportManilaMonthYear.format(start).replace(/ \d{4}$/, '');
    return `${monthPart} ${start.getDate()} – ${end.getDate()}, ${end.getFullYear()}`;
  }
  if (sameYear) {
    const startPart = exportManilaLongDate.format(start).replace(/, \d{4}$/, '');
    return `${startPart} – ${exportManilaLongDate.format(end)}`;
  }
  return `${exportManilaLongDate.format(start)} – ${exportManilaLongDate.format(end)}`;
};

/** Parse created_at / timestamp from incident or feedback rows. */
export const parseReportRecordDate = (row) => {
  const raw = row?.created_at ?? row?.timestamp;
  if (raw == null || raw === '') return null;
  const d = raw instanceof Date ? raw : new Date(typeof raw === 'number' ? raw : raw);
  return Number.isNaN(d.getTime()) ? null : d;
};

/** Format an inclusive date span between two Date objects (Manila long format). */
export const formatDateSpanFromDates = (startDate, endDate) => {
  if (!startDate || !endDate) return '';
  const start = startDate instanceof Date ? startDate : new Date(startDate);
  const end = endDate instanceof Date ? endDate : new Date(endDate);
  if (Number.isNaN(start.getTime()) || Number.isNaN(end.getTime())) return '';

  const sameYear = start.getFullYear() === end.getFullYear();
  const sameMonth = sameYear && start.getMonth() === end.getMonth();
  if (sameMonth) {
    const monthPart = exportManilaMonthYear.format(start).replace(/ \d{4}$/, '');
    return `${monthPart} ${start.getDate()} – ${end.getDate()}, ${end.getFullYear()}`;
  }
  if (sameYear) {
    const startPart = exportManilaLongDate.format(start).replace(/, \d{4}$/, '');
    return `${startPart} – ${exportManilaLongDate.format(end)}`;
  }
  return `${exportManilaLongDate.format(start)} – ${exportManilaLongDate.format(end)}`;
};

/**
 * Resolve DATE / PERIOD label for print metadata from export meta + scoped records.
 * All Time: min/max created_at across incidents & feedback, or empty-state label.
 */
export const resolveReportingPeriodLabel = (meta = {}, incidents = [], feedback = []) => {
  const preset = meta.datePreset || '30d';
  const isAllTime = !preset || preset === 'all';

  if (isAllTime) {
    const dates = [...(incidents || []), ...(feedback || [])]
      .map(parseReportRecordDate)
      .filter(Boolean);
    if (!dates.length) return 'No Recorded Records (All Time)';
    const min = new Date(Math.min(...dates.map((d) => d.getTime())));
    const max = new Date(Math.max(...dates.map((d) => d.getTime())));
    return `${formatDateSpanFromDates(min, max)} (All Time)`;
  }

  return formatExportPeriodRange(
    preset,
    meta.customStart || '',
    meta.customEnd || ''
  );
};

/** Single most frequent venue_type in scoped incidents. */
export const resolveTopVenue = (incidents = []) => {
  const counts = (incidents || []).reduce((acc, row) => {
    const key = normalizeVenue(row.venue_type);
    acc[key] = (acc[key] || 0) + countIncidentPieces(row);
    return acc;
  }, {});
  const top = Object.entries(counts).sort((a, b) => b[1] - a[1])[0];
  return top?.[1] ? top[0] : null;
};

const FEEDBACK_THEME_TERMS = [
  'wallet', 'network', 'lighting', 'camera', 'offline', 'speech', 'voice',
  'scan', 'scanner', 'flash', 'bug', 'crash', 'slow', 'freeze', 'tts',
  'denomination', 'bill', 'coin', 'market', 'transport',
];

/** Extract top recurring terms from feedback summaries, else fall back to top category. */
export const extractTopFeedbackThemes = (feedback = [], topCategory = '') => {
  const counts = {};
  (feedback || []).forEach((row) => {
    const text = `${row.summary || ''} ${row.category || ''} ${row.screen || ''}`.toLowerCase();
    FEEDBACK_THEME_TERMS.forEach((term) => {
      if (text.includes(term)) counts[term] = (counts[term] || 0) + 1;
    });
  });
  const ranked = Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, 3)
    .map(([term]) => term);
  if (ranked.length) return ranked.join(', ');
  return topCategory || '';
};

export const formatExportScopeLabel = (scope) => EXPORT_SCOPE_LABELS[scope] || scope || 'Active Filter';

export const formatExportStatusLabel = (statusFilter) => {
  const match = STATUS_FILTERS.find((item) => item.value === statusFilter);
  return match?.label || 'All Statuses';
};

export const filterIncidentsByStatus = (rows, statusFilter) => {
  const list = rows || [];
  if (!statusFilter || statusFilter === 'all') return list;
  return list.filter((row) => {
    if (statusFilter === 'open') {
      return row.status === STATUS_PENDING || row.status === STATUS_IN_REVIEW;
    }
    if (statusFilter === 'flagged') {
      return row.status === STATUS_IN_REVIEW || row.status === STATUS_CLOSED;
    }
    return row.status === statusFilter;
  });
};

/** Re-apply export dialog filters so print KPIs match the selected extract. */
export const applyExportScopeToIncidents = (incidents = [], meta = {}) => {
  const scope = meta.exportScope || meta.scope || 'period';
  let rows = [...(incidents || [])];
  const preset = meta.datePreset || '30d';
  const { customStart = '', customEnd = '', statusFilter = 'all', source = 'dashboard' } = meta;

  if (scope === 'period' || scope === 'filtered') {
    if (preset && preset !== 'all') {
      rows = filterIncidentsByDateRange(rows, preset, customStart, customEnd);
    }
  } else if (scope === 'all' && source === 'counterfeit' && preset && preset !== 'all') {
    rows = filterIncidentsByDateRange(rows, preset, customStart, customEnd);
  }

  if (scope === 'filtered' && statusFilter && statusFilter !== 'all') {
    rows = filterIncidentsByStatus(rows, statusFilter);
  }

  return rows;
};

export const applyExportScopeToFeedback = (feedback = [], meta = {}) => {
  const scope = meta.exportScope || meta.scope || 'period';
  let rows = [...(feedback || [])];
  const preset = meta.datePreset || '30d';
  const { customStart = '', customEnd = '', source = 'dashboard' } = meta;

  if (scope === 'period' || scope === 'filtered') {
    if (preset && preset !== 'all') {
      rows = filterIncidentsByDateRange(rows, preset, customStart, customEnd);
    }
  } else if (scope === 'all' && source === 'counterfeit' && preset && preset !== 'all') {
    rows = filterIncidentsByDateRange(rows, preset, customStart, customEnd);
  }

  return rows;
};

/** Build normalized metadata labels for executive PDF exports. */
export const buildExportReportMeta = ({
  scope = 'period',
  datePreset = '30d',
  customStart = '',
  customEnd = '',
  statusFilter = 'all',
  source = 'dashboard',
  preparedBy = '',
  referenceDate = new Date(),
} = {}) => {
  const effectivePreset = scope === 'all' && source === 'dashboard' ? 'all' : datePreset;
  const periodRange = formatExportPeriodRange(effectivePreset, customStart, customEnd, referenceDate);
  const scopeLabel = formatExportScopeLabel(scope);
  const statusLabel = formatExportStatusLabel(statusFilter);
  const datePresetLabel = EXPORT_DATE_PRESET_LABELS[effectivePreset] || effectivePreset;

  return {
    scope,
    exportScope: scope,
    datePreset: effectivePreset,
    customStart,
    customEnd,
    statusFilter,
    source,
    preparedBy,
    scopeLabel,
    statusLabel,
    datePresetLabel,
    periodLabel: periodRange,
    periodWithTz: `${periodRange} (PST)`,
    rangeLabel: scope === 'all' && source === 'dashboard' ? 'All Time' : datePresetLabel,
  };
};

/** Top venue types for executive brief narrative. */
export const buildTopVenueLabels = (incidents = [], limit = 2) => {
  const counts = (incidents || []).reduce((acc, row) => {
    const key = row.venue_type || 'Other';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  return Object.entries(counts)
    .sort((a, b) => b[1] - a[1])
    .slice(0, limit)
    .map(([name]) => name);
};

const VENUE_NARRATIVE_LABELS = {
  Palengke: 'wet markets (Palengke)',
  Transport: 'public transport routes',
  Retail: 'retail establishments',
  Other: 'mixed commercial zones',
};

/** Format venue cluster phrase for executive memorandum prose. */
export const formatVenueConcentrationPhrase = (venues = []) => {
  const list = (venues || []).filter(Boolean);
  if (!list.length) return '';
  const phrases = list.map((v) => VENUE_NARRATIVE_LABELS[v] || String(v));
  if (phrases.length === 1) return phrases[0];
  return `${phrases[0]} and ${phrases[1]}`;
};

/** Sum all bill/coin pieces and face value across every incident in scope (fixes ₱0 when none are confirmed). */
export const computeSuspectCurrencyTotals = (incidents = []) => {
  let pieces = 0;
  let value = 0;
  (incidents || []).forEach((row) => {
    (row.items?.length ? row.items : normalizeItems(row)).forEach((item) => {
      const amount = Number(item.denomination ?? item.value ?? item.amount) || 0;
      const qty = Math.max(1, Number(item.quantity ?? item.count) || 1);
      if (Number.isFinite(amount) && amount > 0) {
        pieces += qty;
        value += amount * qty;
      }
    });
  });
  const reconciledPieces = sumIncidentPieces(incidents);
  return { pieces: reconciledPieces || pieces, value };
};

/** Denomination piece counts for visual threat distribution panels. */
export const buildDenomDistribution = (incidents = []) => {
  const map = {};
  (incidents || []).forEach((row) => {
    (row.items?.length ? row.items : normalizeItems(row)).forEach((item) => {
      const amount = Number(item.denomination ?? item.value ?? item.amount) || 0;
      const qty = Math.max(1, Number(item.quantity ?? item.count) || 1);
      const label = formatDenominationLabel(amount, item.instrument_type, { allowUnspecified: true });
      if (!label || label === 'Unspecified Denomination') return;
      if (!map[label]) map[label] = { label, pieces: 0, value: 0, amount };
      map[label].pieces += qty;
      map[label].value += amount * qty;
    });
  });
  const rows = Object.values(map).sort((a, b) => b.pieces - a.pieces);
  const totalPieces = sumIncidentPieces(incidents) || rows.reduce((sum, row) => sum + row.pieces, 0) || 1;
  return rows.map((row) => ({
    ...row,
    pct: Math.round((row.pieces / totalPieces) * 100),
  }));
};

/** Standard Philippine bill denominations (₱1,000 – ₱20) for executive print breakdowns. */
export const STANDARD_BILL_DENOMS = [1000, 500, 200, 100, 50, 20];

export const buildStandardBillDenomDistribution = (incidents = []) => {
  const piecesByAmount = {};
  STANDARD_BILL_DENOMS.forEach((amount) => { piecesByAmount[amount] = 0; });

  (incidents || []).forEach((row) => {
    (row.items?.length ? row.items : normalizeItems(row)).forEach((item) => {
      const amount = Number(item.denomination ?? item.value ?? item.amount) || 0;
      if (!STANDARD_BILL_DENOMS.includes(amount)) return;
      if (isCoinInstrument(amount, item.instrument_type)) return;
      const qty = Math.max(1, Number(item.quantity ?? item.count) || 1);
      piecesByAmount[amount] += qty;
    });
  });

  const grandTotal = sumIncidentPieces(incidents) || 1;
  const standardTotal = Object.values(piecesByAmount).reduce((sum, n) => sum + n, 0);
  const otherPieces = Math.max(0, grandTotal - standardTotal);
  const rows = STANDARD_BILL_DENOMS.map((amount) => {
    const pieces = piecesByAmount[amount];
    const label = formatDenominationLabel(amount, 'note');
    return {
      amount,
      label,
      pieces,
      pct: Math.round((pieces / grandTotal) * 100),
    };
  });
  if (otherPieces > 0) {
    rows.push({
      amount: 0,
      label: 'Other Denominations',
      pieces: otherPieces,
      pct: Math.round((otherPieces / grandTotal) * 100),
    });
  }
  return rows;
};

/** Feedback category counts for Bug / Usability / Suggestion / General bars. */
export const buildFeedbackCategoryCounts = (feedback = []) => {
  const buckets = { Bug: 0, Usability: 0, Suggestion: 0, General: 0 };
  (feedback || []).forEach((row) => {
    const raw = (row.category || 'General').trim();
    const key = Object.keys(buckets).find((k) => raw.toLowerCase().includes(k.toLowerCase())) || 'General';
    buckets[key] += 1;
  });
  const total = Object.values(buckets).reduce((sum, n) => sum + n, 0) || 1;
  return Object.entries(buckets).map(([label, count]) => ({
    label,
    count,
    pct: Math.round((count / total) * 100),
  }));
};

const feedbackCorpusText = (feedback = []) => (feedback || [])
  .map((r) => `${r.category || ''} ${r.summary || ''} ${r.screen || ''} ${r.device || ''}`.toLowerCase())
  .join(' ');

const joinPhraseList = (items = []) => {
  const list = (items || []).filter(Boolean);
  if (!list.length) return '';
  if (list.length === 1) return list[0];
  if (list.length === 2) return `${list[0]} and ${list[1]}`;
  return `${list.slice(0, -1).join(', ')}, and ${list[list.length - 1]}`;
};

/** Detect recurring friction themes from actual user report text. */
export const detectFeedbackFrictionPatterns = (feedback = []) => {
  const corpus = feedbackCorpusText(feedback);
  const patterns = [];
  if (/light|fluorescent|lighting|dim|brightness|glare/.test(corpus)) {
    patterns.push('camera recognition failure under fluorescent lighting');
  }
  if (/freeze|frozen|crash|hang|stuck|switch/.test(corpus)) {
    patterns.push('app freezes during camera switching');
  }
  if (/hold.?to.?speak|voice|speech|tts|delay|slow|recogni/.test(corpus)) {
    patterns.push('delayed hold-to-speak voice recognition response');
  }
  if (/offline|network|connectivity|no internet|signal/.test(corpus)) {
    patterns.push('offline scanning instability during low connectivity');
  }
  if (/scan|scanner|camera|blur|focus/.test(corpus) && patterns.length < 3) {
    patterns.push('intermittent camera scanning errors in field conditions');
  }
  return patterns.length
    ? patterns.slice(0, 3)
    : ['general usability friction during banknote verification'];
};

/** Community accessibility enhancement requests inferred from feedback corpus. */
export const detectAccessibilityRequests = (feedback = []) => {
  const corpus = feedbackCorpusText(feedback);
  const requests = [];
  if (/tts|speech|rate|speed|read aloud|talkback|narrat/.test(corpus)) {
    requests.push('adjustable text-to-speech reading speeds');
  }
  if (/filipino|tagalog|language|local|dialect/.test(corpus)) {
    requests.push('Filipino language audio guidance');
  }
  return requests.length
    ? requests
    : ['enhanced voice guidance and scanner feedback cues'];
};

/** Positive validation note derived from scored positive reports. */
export const synthesizePositiveValidationNote = (feedback = []) => {
  const positive = (feedback || []).filter((r) => r.tag === 'Positive');
  const corpus = feedbackCorpusText(positive.length ? positive : feedback);
  if (/1000|polymer|thousand/.test(corpus)) {
    return 'Despite these friction points, core recognition accuracy for polymer ₱1,000 notes received positive validation from daily users.';
  }
  if (/500|100|genuine|accurate|reliable|works well|positive/.test(corpus)) {
    return 'Despite these friction points, core denomination recognition accuracy received positive validation from active field users.';
  }
  if (positive.length) {
    return `Despite reported friction, ${positive.length} positive submission${positive.length === 1 ? '' : 's'} validated core scanning reliability for routine field use.`;
  }
  return 'Continued acceptance testing is recommended to validate recognition accuracy across polymer-series banknotes under varied lighting conditions.';
};

/** Category share phrase for executive narrative (e.g. "bugs account for 50%..."). */
export const formatCategorySharePhrase = (categoryRows = []) => {
  const ordered = [...categoryRows].sort((a, b) => b.count - a.count);
  const top = ordered[0];
  const second = ordered[1];
  if (!top?.count) return 'no dominant category pattern was observed in this extract';
  if (!second?.count) {
    return `${top.label.toLowerCase()} reports account for ${top.pct}% of incoming logs`;
  }
  return `${top.label.toLowerCase()} account for ${top.pct}% of incoming reports, followed by ${second.label.toLowerCase()} barriers (${second.pct}%)`;
};

/** Denomination vulnerability phrase for Section 2 narrative. */
export const formatDenomVulnerabilityPhrase = (denomDistribution = []) => {
  const active = [...denomDistribution].filter((r) => r.pieces > 0).sort((a, b) => b.pct - a.pct);
  if (!active.length) return 'no denomination clustering was observed in this extract';
  const first = `${formatPeso(active[0].amount)} bills (${active[0].pct}%)`;
  if (active.length === 1) return `${first} representing the highest circulating risk`;
  const second = `${formatPeso(active[1].amount)} bills (${active[1].pct}%)`;
  return `${first} and ${second} representing the highest circulating risk`;
};

export const buildExecutiveStats = (incidents = []) => {
  const list = incidents || [];
  const confirmed = list.filter(isConfirmedFake);
  const denomMap = {};
  confirmed.forEach((row) => {
    (row.items || normalizeItems(row)).forEach((item) => {
      const amount = Number(item.denomination) || 0;
      const qty = Number(item.quantity) || 1;
      const label = formatDenominationLabel(amount, item.instrument_type);
      if (!denomMap[label]) denomMap[label] = { label, pieces: 0, value: 0 };
      denomMap[label].pieces += qty;
      denomMap[label].value += amount * qty;
    });
  });
  const fakeByDenom = Object.values(denomMap).sort((a, b) => b.value - a.value);
  const barangayCounts = list.reduce((acc, row) => {
    const key = row.barangay || 'Unknown';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  const topBarangays = Object.entries(barangayCounts)
    .sort((a, b) => b[1] - a[1])
    .map(([name, count]) => ({ name, count }));
  const interceptedValue = fakeByDenom.reduce((sum, row) => sum + row.value, 0);
  const confirmedPieces = fakeByDenom.reduce((sum, row) => sum + row.pieces, 0);
  const venueCounts = list.reduce((acc, row) => {
    const key = row.venue_type || 'Other';
    acc[key] = (acc[key] || 0) + 1;
    return acc;
  }, {});
  const topVenueRaw = Object.entries(venueCounts).sort((a, b) => b[1] - a[1])[0]?.[0] || '—';
  const venueLabels = {
    Palengke: 'Public Wet Markets',
    Transport: 'Public Transport',
    Retail: 'Retail Establishments',
  };
  return {
    total: list.length,
    confirmedFakes: confirmed.length,
    confirmedPieces,
    topBarangay: topBarangays[0]?.name || '—',
    topDenom: fakeByDenom[0]?.label || '—',
    topVenue: venueLabels[topVenueRaw] || topVenueRaw,
    fakeByDenom,
    topBarangays,
    interceptedValue,
  };
};

const COUNTERFEIT_FULL_SELECT = '*, counterfeit_items(*), case_notes(*), case_photos(*)';

const COUNTERFEIT_CORE_SELECT = [
  'id',
  'case_number',
  'barangay',
  'narrative',
  'is_anonymous',
  'status',
  'created_at',
  'updated_at',
].join(',');

const COUNTERFEIT_WRITABLE_COLUMNS = new Set([
  'status',
  'assigned_officer',
  'finding',
  'field_assessment',
  'transmittal_slip',
  'reporter_name',
  'contact_phone',
  'venue_type',
  'source_location',
  'vision_type',
  'is_anonymous',
  'incident_when',
  'narrative',
]);

const PGRST_MISSING_COLUMN = /Could not find the '([^']+)' column of '([^']+)'/i;

export const formatCounterfeitDbError = (message = '') => {
  const text = String(message || '').trim();
  if (!text) return '';
  if (PGRST_MISSING_COLUMN.test(text) || /schema cache|case_notes|case_photos|counterfeit_items/i.test(text)) {
    return 'Could not save this case. Run supabase/migrations/20261008_erd_links_and_cleanup.sql in the SQL editor, then refresh.';
  }
  return text;
};

const COUNTERFEIT_TEXT_LIMITS = {
  status: 20,
  assigned_officer: 80,
  finding: 80,
  field_assessment: 4000,
  transmittal_slip: 80,
  reporter_name: 80,
  contact_phone: 32,
  venue_type: 80,
  source_location: 120,
  vision_type: 80,
  incident_when: 80,
  narrative: 2000,
};

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const isUuid = (value) => UUID_PATTERN.test(String(value || ''));

const byCreatedAt = (a, b) => new Date(a.created_at || 0) - new Date(b.created_at || 0);

/** Turn a counterfeit_reports row with its child tables into the case shape the pages use. */
export const adaptCounterfeitDbRow = (row = {}) => {
  const hasChildren = ['counterfeit_items', 'case_notes', 'case_photos']
    .some((key) => Array.isArray(row[key]));
  if (!hasChildren) return row;

  const items = (row.counterfeit_items || []).slice().sort(byCreatedAt).map((item) => ({
    denomination: Number(item.denomination),
    instrument_type: item.instrument_type,
    quantity: Math.max(1, Number(item.quantity) || 1),
    count: Math.max(1, Number(item.quantity) || 1),
  }));
  const entries = (row.case_notes || []).slice().sort(byCreatedAt);
  const notes = entries
    .filter((entry) => entry.entry_type === 'note')
    .map((entry) => ({
      id: entry.id,
      text: entry.body,
      created_at: entry.created_at,
      author: 'Intake Officer',
    }));
  const timeline = entries
    .filter((entry) => entry.entry_type === 'timeline')
    .map((entry) => ({
      id: entry.id,
      label: entry.label || 'Update',
      at: entry.created_at,
      detail: entry.body,
    }));
  const photos = (row.case_photos || []).slice().sort(byCreatedAt).map((photo) => ({
    id: photo.id,
    url: photo.photo_url,
    caption: photo.uploaded_by ? '' : 'Reporter photo',
  }));
  const reporterPhoto = (row.case_photos || []).find((photo) => !photo.uploaded_by);

  const rest = { ...row };
  delete rest.counterfeit_items;
  delete rest.case_notes;
  delete rest.case_photos;
  return {
    ...rest,
    items,
    denomination: items[0]?.denomination ?? 0,
    instrument_type: items[0]?.instrument_type || '',
    bill_photo_url: reporterPhoto?.photo_url || '',
    investigation_findings: serializeCaseDocket({
      notes,
      timeline,
      assessment: row.field_assessment || '',
      finding: row.finding || '',
      items,
      photos,
    }),
  };
};

const clipText = (value, max) => {
  if (typeof value !== 'string') return value;
  return value.trim().slice(0, max);
};

export const sanitizeCounterfeitUpdate = (updates = {}) => {
  const body = {};
  Object.entries(updates || {}).forEach(([key, value]) => {
    if (!COUNTERFEIT_WRITABLE_COLUMNS.has(key) || value === undefined) return;
    if (typeof value === 'string' && COUNTERFEIT_TEXT_LIMITS[key]) {
      body[key] = clipText(value, COUNTERFEIT_TEXT_LIMITS[key]);
      return;
    }
    body[key] = value;
  });
  return body;
};

export async function fetchCounterfeitRows() {
  for (const columns of [COUNTERFEIT_FULL_SELECT, '*']) {
    const result = await supabase
      .from('counterfeit_reports')
      .select(columns)
      .order('created_at', { ascending: false });
    if (!result.error) {
      const rows = Array.isArray(result.data) ? result.data : [];
      return { data: rows.map(adaptCounterfeitDbRow), error: null };
    }
  }
  const core = await supabase
    .from('counterfeit_reports')
    .select(COUNTERFEIT_CORE_SELECT)
    .order('created_at', { ascending: false });
  return {
    data: Array.isArray(core.data) ? core.data : [],
    error: core.error || null,
  };
}

export async function loadCounterfeitReports() {
  const { data, error } = await fetchCounterfeitRows();
  if (error) {
    console.error('[Supabase Error loading counterfeit reports]:', error);
    const migrationHint = formatCounterfeitDbError(error.message);
    return {
      rows: [],
      usedMock: false,
      error: migrationHint && migrationHint !== error.message
        ? migrationHint
        : `Unable to load counterfeit cases: ${describeError(error)}`,
      rawError: error,
    };
  }
  return {
    rows: collapseReporterCorrections(
      data.map((row, idx) => mapCounterfeitRow(row, idx + 1)),
    ),
    usedMock: false,
    error: '',
  };
}

/** Fold follow-up correction rows into the original case so admin sees one report. */
export function collapseReporterCorrections(rows = []) {
  const list = Array.isArray(rows) ? rows.slice() : [];
  const byCase = new Map(
    list.map((row) => [String(row.case_number || '').trim(), row]),
  );
  const hide = new Set();

  const applyUpdate = (target, source) => {
    target.denomination = source.denomination;
    target.items = source.items;
    target.barangay = source.barangay;
    target.suspected_reason = source.suspected_reason;
    target.venue_type = source.venue_type;
    target.source_location = source.source_location;
    target.when_happened = source.when_happened;
    target.photos = source.photos;
    target.bill_photo_url = source.bill_photo_url;
    target.is_anonymous = source.is_anonymous;
    target.reporter_name = source.reporter_name;
    target.contact_phone = source.contact_phone;
    target.vision_type = source.vision_type;
    target.reporter_updated = true;
    target.correction_of = '';
  };

  list.forEach((row) => {
    const parentKey = String(row.correction_of || '').trim();
    if (!parentKey) return;
    const parent = byCase.get(parentKey);
    if (!parent || parent === row) {
      row.reporter_updated = true;
      return;
    }
    const rowTime = Date.parse(row.created_at || '') || 0;
    const parentTime = Date.parse(parent.created_at || '') || 0;
    if (rowTime >= parentTime) applyUpdate(parent, row);
    hide.add(row.id);
  });

  return list.filter((row) => !hide.has(row.id));
}

export const docketPayload = (updates = {}) => {
  const body = sanitizeCounterfeitUpdate(updates);
  if (updates.investigation_findings) {
    const docket = parseCaseDocket(updates.investigation_findings);
    body.field_assessment = clipText(docket.assessment || '', COUNTERFEIT_TEXT_LIMITS.field_assessment);
    if (!body.finding && docket.finding) {
      body.finding = clipText(docket.finding, COUNTERFEIT_TEXT_LIMITS.finding);
    }
  }
  return body;
};

/** Rows for case_notes: only entries with database ids (new ones use crypto.randomUUID). */
export const caseNoteRows = (reportId, docket = {}, adminId = null) => [
  ...(docket.notes || []).map((note) => ({
    id: note.id,
    counterfeit_report_id: reportId,
    admin_id: adminId || undefined,
    entry_type: 'note',
    label: null,
    body: clipText(String(note.text || ''), 2000),
    created_at: note.created_at || new Date().toISOString(),
  })),
  ...(docket.timeline || []).map((event) => ({
    id: event.id,
    counterfeit_report_id: reportId,
    admin_id: adminId || undefined,
    entry_type: 'timeline',
    label: clipText(String(event.label || 'Update'), 80),
    body: clipText(String(event.detail || event.label || 'Update'), 2000),
    created_at: event.at || new Date().toISOString(),
  })),
].filter((row) => isUuid(row.id) && row.body).map((row) => {
  if (!row.admin_id) {
    const next = { ...row };
    delete next.admin_id;
    return next;
  }
  return row;
});

export async function saveCounterfeitDocket(id, updates = {}) {
  const body = docketPayload(updates);
  if (Object.keys(body).length) {
    const { data, error } = await supabase
      .from('counterfeit_reports')
      .update(body)
      .eq('id', id)
      .select('id');
    if (error) return { error };
    if (!data?.length) {
      return { error: { message: 'Case update did not apply. Refresh and try again.' } };
    }
  }

  if (!updates.investigation_findings) return { error: null };
  const docket = parseCaseDocket(updates.investigation_findings);

  const { data: authData } = await supabase.auth.getUser();
  const adminId = authData?.user?.id || null;

  const noteRows = caseNoteRows(id, docket, adminId);
  if (noteRows.length) {
    const { error } = await supabase
      .from('case_notes')
      .upsert(noteRows, { onConflict: 'id', ignoreDuplicates: true });
    if (error) return { error };
  }

  const photos = (docket.photos || []).filter((photo) => isUuid(photo?.id) && photo.url);
  if (photos.length) {
    const photoRows = photos.map((photo) => {
      const row = { id: photo.id, counterfeit_report_id: id, photo_url: photo.url };
      if (adminId) row.uploaded_by = adminId;
      return row;
    });
    const { error } = await supabase
      .from('case_photos')
      .upsert(photoRows, { onConflict: 'id', ignoreDuplicates: true });
    if (error) return { error };
  }

  const keepIds = photos.map((photo) => photo.id);
  if (!keepIds.length) {
    const { error: removeError } = await supabase
      .from('case_photos')
      .delete()
      .eq('counterfeit_report_id', id);
    return { error: removeError || null };
  }

  const { data: existingPhotos, error: listError } = await supabase
    .from('case_photos')
    .select('id')
    .eq('counterfeit_report_id', id);
  if (listError) return { error: listError };

  const keep = new Set(keepIds);
  const removeIds = (existingPhotos || []).map((photo) => photo.id).filter((photoId) => !keep.has(photoId));
  if (!removeIds.length) return { error: null };

  const { error: removeError } = await supabase
    .from('case_photos')
    .delete()
    .in('id', removeIds);
  return { error: removeError || null };
};

export const INCIDENT_CSV_HEADERS = [
    'Case ID',
    'Date Reported',
    'Denomination',
    'Quantity',
    'Barangay',
    'Venue',
    'Place',
    'When',
    'Narrative',
    'Vision Type',
    'Report Mode',
    'Reporter Name',
    'Contact',
    'Status',
    'Finding',
    'Assigned Officer',
    'Turn-over Slip #',
  ];

const incidentExportRows = (rows) =>
  (rows || []).map((row) => {
    const items = row.items || normalizeItems(row);
    const { date } = formatDateTime(row.created_at);
    const docket = parseCaseDocket(row.investigation_findings);
    return [
      row.case_number,
      date,
      formatItemsLine(items),
      itemsQuantity(items),
      row.barangay,
      row.venue_type,
      row.source_location && row.source_location !== 'Not provided' ? row.source_location : '—',
      row.when_happened || '—',
      row.suspected_reason || '—',
      row.vision_type || 'Not provided',
      row.is_anonymous ? 'Anonymous' : 'Assistance',
      row.is_anonymous ? '—' : (row.reporter_name || '—'),
      row.is_anonymous ? '—' : (row.contact_phone || '—'),
      row.status,
      row.finding || docket.finding || '—',
      row.assigned_officer || '—',
      row.transmittal_slip || '—',
    ];
  });

export const downloadIncidentCsv = (rows) => {
  const csvCell = (value) => {
    let text = String(value ?? '');
    if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`;
    return `"${text.replace(/"/g, '""')}"`;
  };
  const header = INCIDENT_CSV_HEADERS;
  const body = incidentExportRows(rows);
  const csv = `\uFEFF${[header, ...body]
    .map((line) => line.map((v) => csvCell(v)).join(','))
    .join('\r\n')}`;
  const blob = new Blob([csv], { type: 'text/csv;charset=utf-8;' });
  const link = document.createElement('a');
  link.href = URL.createObjectURL(blob);
  const stamp = new Date().toISOString().slice(0, 10);
  link.download = `PDAO_Counterfeit_Masterlist_${stamp}.csv`;
  link.click();
  URL.revokeObjectURL(link.href);
};

export const downloadIncidentExcel = async (rows) => {
  const { downloadExcelWorkbook } = await import('./exportSpreadsheet.js');
  const stamp = new Date().toISOString().slice(0, 10);
  downloadExcelWorkbook(
    incidentExportRows(rows),
    `PDAO_Counterfeit_Masterlist_${stamp}.xlsx`,
    INCIDENT_CSV_HEADERS,
    (row) => row
  );
};
