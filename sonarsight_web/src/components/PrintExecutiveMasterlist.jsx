import { useEffect, useMemo } from 'react';
import {
  FINDING_GENUINE,
  FINDING_UNRESOLVED,
  STATUS_CLOSED,
  STATUS_IN_REVIEW,
  STATUS_PENDING,
  applyExportScopeToFeedback,
  applyExportScopeToIncidents,
  buildExecutiveStats,
  buildFeedbackCategoryCounts,
  buildFullVenueBreakdown,
  buildStandardBillDenomDistribution,
  computeSuspectCurrencyTotals,
  formatDateTime,
  formatItemsLine,
  formatPeso,
  formatPrintAssignedOfficer,
  inferFinding,
  normalizeVenue,
  parseCaseDocket,
  parseReportRecordDate,
  resolveReportingPeriodLabel,
  sumIncidentPieces,
} from '../lib/counterfeitIncidents';
import PdaoLogo, { VALENZUELA_SEAL_SRC } from './print/PdaoLogo';
import { ColumnChart, DonutChart, HorizontalBarChart } from './print/ReportCharts';

if (typeof window !== 'undefined') {
  // The report is printed moments after it mounts, so the seal must already be cached.
  new Image().src = VALENZUELA_SEAL_SRC;
}

const OFFICE_ADDRESS = 'City Hall, MacArthur Highway, Karuhatan, Valenzuela City';
const OFFICE_CONTACT = 'Tel. No. 8352-1000  |  www.valenzuela.gov.ph';
const DEFAULT_PREPARER = 'PDAO Digital Services Unit';
const ROMAN = ['I', 'II', 'III', 'IV', 'V', 'VI', 'VII', 'VIII'];
const NUMBER_WORDS = [
  'zero', 'one', 'two', 'three', 'four', 'five', 'six', 'seven', 'eight', 'nine', 'ten',
  'eleven', 'twelve', 'thirteen', 'fourteen', 'fifteen', 'sixteen', 'seventeen', 'eighteen', 'nineteen', 'twenty',
];

const SENTIMENT_COLORS = { Positive: '#1E7B34', Neutral: '#D49A00', Negative: '#B42318' };

const CATEGORY_PLURALS = {
  Bug: 'bug reports',
  Usability: 'usability concerns',
  Suggestion: 'suggestions',
  General: 'general comments',
};

const VENUE_PHRASES = {
  'Palengke / Wet Market': 'wet markets (palengke)',
  'Tindahan / Retail': 'sari-sari stores and retail shops',
  'Public Transport': 'public transport',
  'Other / Unspecified': 'other or unspecified locations',
};

const VENUE_CONTEXT = {
  'Palengke / Wet Market': 'Wet markets involve quick cash exchanges in crowded and often dimly lit stalls, which makes it harder for persons with visual impairment to check the bills they receive as change.',
  'Tindahan / Retail': 'Sari-sari stores and small retail shops handle frequent low-value cash transactions where change is given quickly and is rarely inspected.',
  'Public Transport': 'Fares are paid inside moving and crowded vehicles, leaving passengers little time to inspect the change they receive.',
  'Other / Unspecified': 'A number of reports did not state where the bill was received; encouraging reporters to indicate the location will improve future analysis.',
};

/** "three (3)" style used in Philippine government correspondence. */
const spell = (n) => {
  const value = Number(n) || 0;
  return value <= 20 ? `${NUMBER_WORDS[value]} (${value})` : String(value);
};
const plural = (n, one, many = `${one}s`) => (Number(n) === 1 ? one : many);
const isAre = (n) => (Number(n) === 1 ? 'is' : 'are');
const wasWere = (n) => (Number(n) === 1 ? 'was' : 'were');
const pctOf = (part, whole) => (whole ? Math.round((part / whole) * 100) : 0);
const capitalize = (text) => (text ? text.charAt(0).toUpperCase() + text.slice(1) : text);

const withBarangay = (name) => (/^(barangay|brgy\.?)\s/i.test(name) ? name : `Barangay ${name}`);

const manilaLongDate = new Intl.DateTimeFormat('en-US', {
  timeZone: 'Asia/Manila',
  year: 'numeric',
  month: 'long',
  day: 'numeric',
});

const documentControlNo = (referenceDate = new Date()) => {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone: 'Asia/Manila',
    year: 'numeric',
    month: '2-digit',
  }).formatToParts(referenceDate);
  const year = parts.find((p) => p.type === 'year')?.value || '0000';
  const month = parts.find((p) => p.type === 'month')?.value || '00';
  return `PDAO-VAL-SNS-${year}${month}-RPT`;
};

const denomShort = (label) => {
  if (!label) return null;
  const match = String(label).match(/₱[\d,]+/);
  return match ? match[0] : label;
};

const excerpt = (text, max = 160) => {
  const raw = String(text || '').trim();
  if (!raw) return '—';
  return raw.length <= max ? raw : `${raw.slice(0, max - 1)}…`;
};

const feedbackReportId = (row, index) => {
  if (row?.id) return `FB-${String(row.id).slice(0, 8).toUpperCase()}`;
  return `FB-${String(index + 1).padStart(4, '0')}`;
};

const feedbackDate = (row) => {
  if (row?.created_at) return formatDateTime(row.created_at).date;
  if (row?.timestamp) return formatDateTime(new Date(row.timestamp).toISOString()).date;
  return row?.timeLabel || '—';
};

const incidentFinding = (row) => (
  row?.finding || inferFinding(row?.status, parseCaseDocket(row?.investigation_findings || ''), row)
);

const incidentFindingNote = (row) => {
  const finding = incidentFinding(row);
  if (finding) return finding;
  if (row?.status === STATUS_IN_REVIEW) return 'For field inspection';
  if (row?.status === STATUS_CLOSED) return 'No finding recorded';
  return 'For verification';
};

const denomNarrative = (rows) => {
  const active = rows.filter((r) => r.pieces > 0).sort((a, b) => b.pieces - a.pieces);
  if (!active.length) return 'None of the reported items had a recognizable bill denomination.';
  const name = (row) => (row.amount ? `the ${denomShort(row.label)} bill` : 'other denominations');
  const [top, second] = active;
  let text = `${capitalize(name(top))} accounted for the largest share of suspect banknotes with ${spell(top.pieces)} ${plural(top.pieces, 'piece')} (${top.pct}%)`;
  text += second
    ? `, followed by ${name(second)} with ${spell(second.pieces)} ${plural(second.pieces, 'piece')} (${second.pct}%).`
    : '. No other denomination was reported.';
  if (top.amount >= 500) {
    text += ' High-value bills cause the greatest loss per piece to the person who receives them and are the usual target of counterfeiters.';
  } else if (top.amount >= 100) {
    text += ' Mid-value bills are used in everyday purchases and are less likely to be closely inspected by the receiver.';
  } else if (top.amount > 0) {
    text += ' Low-value bills are passed in small, quick transactions such as fares and market change, where bills are seldom checked.';
  }
  return text;
};

const venueNarrative = (rows) => {
  const active = rows.filter((r) => r.count > 0).sort((a, b) => b.count - a.count);
  if (!active.length) return 'No place of incident was recorded for the reported bills.';
  const [top, second] = active;
  let text = `Most suspect bills were received in ${VENUE_PHRASES[top.label] || top.label} with ${spell(top.count)} ${plural(top.count, 'piece')} (${top.pct}%)`;
  text += second
    ? `, followed by ${VENUE_PHRASES[second.label] || second.label} with ${spell(second.count)} (${second.pct}%).`
    : '.';
  if (VENUE_CONTEXT[top.label]) text += ` ${VENUE_CONTEXT[top.label]}`;
  return text;
};

export default function PrintExecutiveMasterlist({
  incidents = [],
  feedback = [],
  includePatternSummary = true,
  preparedBy = DEFAULT_PREPARER,
  meta = {},
}) {
  const feedbackInScope = meta?.source !== 'counterfeit';
  const scopedIncidents = useMemo(
    () => applyExportScopeToIncidents(incidents, meta),
    [incidents, meta]
  );
  // Counterfeit-only exports must never pull user feedback into the PDF.
  const scopedFeedback = useMemo(() => {
    if (!feedbackInScope) return [];
    return applyExportScopeToFeedback(feedback, meta);
  }, [feedback, meta, feedbackInScope]);

  const reportingPeriod = useMemo(
    () => resolveReportingPeriodLabel(meta, scopedIncidents, scopedFeedback),
    [meta, scopedIncidents, scopedFeedback]
  );

  const referenceDate = useMemo(() => {
    const dates = [...scopedIncidents, ...scopedFeedback]
      .map(parseReportRecordDate)
      .filter(Boolean);
    if (dates.length) return new Date(Math.max(...dates.map((d) => d.getTime())));
    return new Date();
  }, [scopedIncidents, scopedFeedback]);

  const controlNo = documentControlNo(referenceDate);
  const datePrepared = manilaLongDate.format(new Date());

  useEffect(() => {
    let previousTitle = null;
    const onBeforePrint = () => {
      previousTitle = document.title;
      document.title = `${controlNo} SonarSight Monitoring Report`;
    };
    const onAfterPrint = () => {
      if (previousTitle !== null) document.title = previousTitle;
      previousTitle = null;
    };
    window.addEventListener('beforeprint', onBeforePrint);
    window.addEventListener('afterprint', onAfterPrint);
    return () => {
      window.removeEventListener('beforeprint', onBeforePrint);
      window.removeEventListener('afterprint', onAfterPrint);
    };
  }, [controlNo]);

  // —— Counterfeit figures ——
  const stats = buildExecutiveStats(scopedIncidents);
  const totalIncidents = stats.total;
  const hasIncidents = totalIncidents > 0;
  const { value: suspectValue, pieces: flaggedPieces } = computeSuspectCurrencyTotals(scopedIncidents);
  const totalPieces = sumIncidentPieces(scopedIncidents) || flaggedPieces;
  const denomDistribution = buildStandardBillDenomDistribution(scopedIncidents);
  const venueBreakdown = useMemo(() => buildFullVenueBreakdown(scopedIncidents), [scopedIncidents]);
  const knownBarangays = (stats.topBarangays || []).filter((b) => b.name && b.name !== 'Unknown');
  const barangayRows = knownBarangays.slice(0, 5);
  const topBarangay = barangayRows[0]?.name || null;
  const topDenomRow = [...denomDistribution].filter((r) => r.pieces > 0 && r.amount).sort((a, b) => b.pieces - a.pieces)[0];
  const topDenom = topDenomRow ? denomShort(topDenomRow.label) : null;

  const statusCounts = {
    [STATUS_PENDING]: scopedIncidents.filter((r) => (r.status || STATUS_PENDING) === STATUS_PENDING).length,
    [STATUS_IN_REVIEW]: scopedIncidents.filter((r) => r.status === STATUS_IN_REVIEW).length,
    [STATUS_CLOSED]: scopedIncidents.filter((r) => r.status === STATUS_CLOSED).length,
  };
  const openCases = statusCounts[STATUS_PENDING] + statusCounts[STATUS_IN_REVIEW];
  const confirmedCases = stats.confirmedFakes;
  const genuineCases = scopedIncidents.filter((r) => incidentFinding(r) === FINDING_GENUINE).length;
  const unresolvedCases = scopedIncidents.filter((r) => incidentFinding(r) === FINDING_UNRESOLVED).length;

  // —— Feedback figures ——
  const totalFeedback = scopedFeedback.length;
  const hasFeedback = totalFeedback > 0;
  const sentimentValues = ['Positive', 'Neutral', 'Negative'].map((label) => ({
    label,
    value: scopedFeedback.filter((r) => r.tag === label).length,
    color: SENTIMENT_COLORS[label],
  }));
  const scoredFeedback = sentimentValues.reduce((sum, r) => sum + r.value, 0);
  const sentimentRows = sentimentValues.map((r) => ({ ...r, pct: pctOf(r.value, scoredFeedback) }));
  const unscoredFeedback = totalFeedback - scoredFeedback;
  const negativeFeedback = sentimentRows.find((r) => r.label === 'Negative').value;

  const categoryRows = buildFeedbackCategoryCounts(scopedFeedback)
    .filter((r) => CATEGORY_PLURALS[r.label]);
  const categoryCount = (label) => categoryRows.find((r) => r.label === label)?.count || 0;
  const rankedCategories = [...categoryRows].filter((r) => r.count > 0).sort((a, b) => b.count - a.count);

  const visionRows = useMemo(() => {
    const counts = scopedFeedback.reduce((acc, row) => {
      const key = String(row.visionType || '').trim() || 'Not provided';
      acc[key] = (acc[key] || 0) + 1;
      return acc;
    }, {});
    return Object.entries(counts)
      .sort((a, b) => b[1] - a[1])
      .map(([label, count]) => ({ label, count, pct: pctOf(count, scopedFeedback.length) }));
  }, [scopedFeedback]);

  const showPanels = meta?.source === 'counterfeit' ? true : includePatternSummary !== false;
  const showIncidentAnalysis = showPanels && hasIncidents;
  const showFeedbackAnalysis = showPanels && hasFeedback;

  // Section, table, and figure numbers follow what actually renders.
  let sectionIndex = 0;
  const nextSection = () => ROMAN[sectionIndex++];
  let tableIndex = 0;
  const nextTable = () => ++tableIndex;
  let figureIndex = 0;
  const nextFigure = () => ++figureIndex;
  const annexes = [
    hasIncidents ? 'incidents' : null,
    hasFeedback ? 'feedback' : null,
  ].filter(Boolean);
  const annexLetter = (key) => String.fromCharCode(65 + annexes.indexOf(key));
  let annexSentence = null;
  if (hasIncidents && hasFeedback) {
    annexSentence = 'The complete register of incidents and the log of user feedback are attached as Annexes A and B, respectively.';
  } else if (hasIncidents) {
    annexSentence = 'The complete register of incidents is attached as Annex A.';
  } else if (hasFeedback) {
    annexSentence = 'The complete log of user feedback is attached as Annex A.';
  }

  const reportSubject = feedbackInScope
    ? 'Monitoring Report on Counterfeit Currency Incidents and Assistive Application Feedback'
    : 'Monitoring Report on Counterfeit Currency Incidents';

  // —— Narrative ——
  const periodClause = /^no recorded/i.test(reportingPeriod)
    ? 'covering all recorded dates'
    : `for the period ${reportingPeriod}`;
  const purposeText = feedbackInScope
    ? `This report presents the results of the SonarSight monitoring ${periodClause}. It covers the counterfeit currency incidents reported through the SonarSight assistive application and the feedback submitted by its users, and is submitted for the information and appropriate action of the Office.`
    : `This report presents the counterfeit currency incidents reported through the SonarSight assistive application ${periodClause}, and is submitted for the information and appropriate action of the Office.`;

  let incidentSummaryText;
  if (hasIncidents) {
    incidentSummaryText = `A total of ${spell(totalIncidents)} counterfeit currency ${plural(totalIncidents, 'incident was', 'incidents were')} recorded during the period, involving ${spell(totalPieces)} suspect ${plural(totalPieces, 'banknote')} with a combined face value of ${formatPeso(suspectValue)}. Of these, ${spell(confirmedCases)} ${plural(confirmedCases, 'case has', 'cases have')} been confirmed counterfeit, while ${spell(openCases)} ${plural(openCases, 'case remains', 'cases remain')} open for verification.`;
    if (topBarangay) {
      incidentSummaryText += ` ${withBarangay(topBarangay)} recorded the highest number of incidents${topDenom ? `, and the ${topDenom} bill was the most frequently reported denomination` : ''}.`;
    }
  } else {
    incidentSummaryText = 'No counterfeit currency incidents were recorded during the period. Routine monitoring through the SonarSight system remains in effect across Valenzuela City.';
  }

  let feedbackSummaryText = null;
  if (feedbackInScope) {
    if (hasFeedback) {
      const topCategory = rankedCategories[0];
      feedbackSummaryText = `During the same period, ${spell(totalFeedback)} feedback ${plural(totalFeedback, 'submission was', 'submissions were')} received from application users`;
      if (topCategory) {
        feedbackSummaryText += topCategory.count / totalFeedback > 0.5
          ? `, most of which were ${CATEGORY_PLURALS[topCategory.label]}.`
          : `, with ${CATEGORY_PLURALS[topCategory.label]} being the most common.`;
      } else {
        feedbackSummaryText += '.';
      }
    } else {
      feedbackSummaryText = 'No feedback was received from application users during the period.';
    }
  }

  const statusText = (() => {
    let text = `Of the ${spell(totalIncidents)} reported ${plural(totalIncidents, 'case')}, ${spell(statusCounts[STATUS_PENDING])} ${isAre(statusCounts[STATUS_PENDING])} pending verification, ${spell(statusCounts[STATUS_IN_REVIEW])} ${isAre(statusCounts[STATUS_IN_REVIEW])} under review, and ${spell(statusCounts[STATUS_CLOSED])} ${plural(statusCounts[STATUS_CLOSED], 'has', 'have')} been closed.`;
    const findings = [
      confirmedCases ? `${spell(confirmedCases)} confirmed counterfeit` : null,
      genuineCases ? `${spell(genuineCases)} verified genuine` : null,
      unresolvedCases ? `${spell(unresolvedCases)} unresolved` : null,
    ].filter(Boolean);
    if (findings.length) {
      text += ` In terms of verification findings, ${findings.length > 1 ? `${findings.slice(0, -1).join(', ')} and ${findings[findings.length - 1]}` : findings[0]} ${plural(confirmedCases + genuineCases + unresolvedCases, 'case was', 'cases were')} recorded.`;
    }
    text += openCases
      ? ' Open cases require verification before confirmed counterfeit notes can be endorsed to the Bangko Sentral ng Pilipinas (BSP).'
      : ' All cases within the period have been acted upon.';
    return text;
  })();

  const barangayText = (() => {
    if (!topBarangay) return 'The barangay of incident was not recorded for the reported cases.';
    const top = barangayRows[0];
    let text = `${withBarangay(top.name)} recorded the highest number of incidents with ${spell(top.count)} (${pctOf(top.count, totalIncidents)}% of all cases).`;
    text += knownBarangays.length > 1
      ? ` In total, ${spell(knownBarangays.length)} barangays reported at least one incident during the period.`
      : ' No other barangay reported an incident during the period.';
    text += ' Barangays with repeated reports should be given priority in awareness activities and in coordination with barangay officials.';
    return text;
  })();

  const sentimentText = (() => {
    if (!scoredFeedback) return 'None of the submissions have been classified by sentiment yet.';
    const [pos, neu, neg] = sentimentRows;
    let text = `Of the ${spell(scoredFeedback)} ${plural(scoredFeedback, 'submission')} classified by sentiment, ${spell(pos.value)} ${wasWere(pos.value)} positive (${pos.pct}%), ${spell(neu.value)} neutral (${neu.pct}%), and ${spell(neg.value)} negative (${neg.pct}%).`;
    const dominant = [...sentimentRows].sort((a, b) => b.value - a.value)[0];
    if (dominant.label === 'Positive') text += ' This indicates that users are generally satisfied with the application.';
    if (dominant.label === 'Neutral') text += ' Most responses were neutral, consisting mainly of comments and requests rather than complaints.';
    if (dominant.label === 'Negative') text += ' The large share of negative responses points to user difficulties that should be addressed in the next application update.';
    if (unscoredFeedback > 0) {
      text += ` ${capitalize(spell(unscoredFeedback))} ${plural(unscoredFeedback, 'submission has', 'submissions have')} no sentiment classification.`;
    }
    return text;
  })();

  const categoryText = (() => {
    if (!rankedCategories.length) return 'No feedback categories were recorded.';
    const [top, second] = rankedCategories;
    let text = `${capitalize(CATEGORY_PLURALS[top.label])} formed the largest group with ${spell(top.count)} (${top.pct}%)`;
    text += second ? `, followed by ${CATEGORY_PLURALS[second.label]} with ${spell(second.count)} (${second.pct}%).` : '.';
    const bugs = categoryCount('Bug');
    text += bugs
      ? ` ${capitalize(spell(bugs))} bug ${plural(bugs, 'report was', 'reports were')} filed and should be forwarded to the development team for correction.`
      : ' No bug reports were filed during the period.';
    return text;
  })();

  const visionText = (() => {
    const top = visionRows[0];
    if (!top) return '';
    const lead = top.label === 'Not provided'
      ? `Most submissions did not indicate a vision type (${spell(top.count)}, ${top.pct}%).`
      : `Most submissions came from users who reported their vision type as "${top.label}" (${spell(top.count)}, ${top.pct}%).`;
    return `${lead} This profile helps the Office ensure that application improvements match the needs of the persons with disability who use it.`;
  })();

  const recommendations = [];
  if (openCases) {
    recommendations.push(`Complete the verification of the ${spell(openCases)} open ${plural(openCases, 'case')} and endorse confirmed counterfeit notes to the Bangko Sentral ng Pilipinas (BSP) in accordance with its guidelines.`);
  }
  if (topBarangay) {
    const topVenue = [...venueBreakdown].filter((r) => r.count > 0 && r.label !== 'Other / Unspecified').sort((a, b) => b.count - a.count)[0];
    recommendations.push(`Conduct a counterfeit awareness and bill-checking orientation for persons with disability and local vendors in ${withBarangay(topBarangay)}${topVenue ? `, with emphasis on ${VENUE_PHRASES[topVenue.label]}` : ''}.`);
  }
  if (topDenom) {
    recommendations.push(`Feature the security features of the ${topDenom} bill in PDAO information materials using the BSP "Feel, Look, and Tilt" method, in formats accessible to persons with visual impairment.`);
  }
  const bugAndUsability = categoryCount('Bug') + categoryCount('Usability');
  if (bugAndUsability) {
    recommendations.push(`Forward the ${spell(bugAndUsability)} bug and usability ${plural(bugAndUsability, 'report')} to the SonarSight development team for correction in the next application update.`);
  }
  if (categoryCount('Suggestion')) {
    recommendations.push(`Evaluate the ${spell(categoryCount('Suggestion'))} user ${plural(categoryCount('Suggestion'), 'suggestion')} for possible inclusion in future application updates.`);
  }
  if (negativeFeedback) {
    recommendations.push(`Review the ${spell(negativeFeedback)} negative ${plural(negativeFeedback, 'response')} and, where contact details are available, follow up with the users concerned.`);
  }
  recommendations.push('Continue the regular monitoring of counterfeit currency reports and user feedback through the SonarSight Administrative Portal.');

  const hasNamedPreparer = preparedBy && preparedBy !== DEFAULT_PREPARER;

  const sortedIncidents = useMemo(
    () => [...scopedIncidents].sort((a, b) => new Date(a.created_at || 0) - new Date(b.created_at || 0)),
    [scopedIncidents]
  );
  const sortedFeedback = useMemo(
    () => [...scopedFeedback].sort((a, b) => (a.timestamp || 0) - (b.timestamp || 0)),
    [scopedFeedback]
  );

  const sourceNote = `Source: SonarSight Administrative Portal, ${reportingPeriod}.`;

  return (
    <div id="print-executive-report" className="print-executive-report hidden print:block bg-white">
      <style>{`@page { @bottom-left { content: "Ref. No. ${controlNo}"; } }`}</style>
      <div className="rpt-doc">
        <header className="rpt-letterhead">
          <div className="rpt-letterhead__logo rpt-letterhead__logo--left">
            <img src={VALENZUELA_SEAL_SRC} alt="Official Seal of the City Government of Valenzuela" className="rpt-seal" />
          </div>
          <div className="rpt-letterhead__text">
            <p className="rpt-lh-republic">Republic of the Philippines</p>
            <p className="rpt-lh-city">City Government of Valenzuela</p>
            <p className="rpt-lh-office">Persons with Disability Affairs Office</p>
            <p className="rpt-lh-address">{OFFICE_ADDRESS}</p>
            <p className="rpt-lh-address">{OFFICE_CONTACT}</p>
          </div>
          <div className="rpt-letterhead__logo rpt-letterhead__logo--right">
            <PdaoLogo className="rpt-pdao-logo" />
          </div>
        </header>
        <div className="rpt-letterhead-rule" aria-hidden="true" />

        <div className="rpt-title-block">
          <h1 className="rpt-title">Monitoring Report</h1>
          <p className="rpt-subtitle">
            {feedbackInScope
              ? 'SonarSight Counterfeit Currency and Assistive Application Monitoring'
              : 'SonarSight Counterfeit Currency Incident Monitoring'}
          </p>
        </div>

        <table className="rpt-memo">
          <tbody>
            <tr><th scope="row">For</th><td className="rpt-memo__colon">:</td><td><strong>The Head of Office</strong><br />Persons with Disability Affairs Office, Valenzuela City</td></tr>
            <tr><th scope="row">From</th><td className="rpt-memo__colon">:</td><td>SonarSight Digital Monitoring Unit</td></tr>
            <tr><th scope="row">Subject</th><td className="rpt-memo__colon">:</td><td><strong className="rpt-upper">{reportSubject}</strong></td></tr>
            <tr><th scope="row">Period</th><td className="rpt-memo__colon">:</td><td>{reportingPeriod}</td></tr>
            <tr><th scope="row">Date</th><td className="rpt-memo__colon">:</td><td>{datePrepared}</td></tr>
            <tr><th scope="row">Ref. No.</th><td className="rpt-memo__colon">:</td><td>{controlNo}</td></tr>
          </tbody>
        </table>
        <div className="rpt-memo-rule" aria-hidden="true" />

        <section className="rpt-section">
          <h2 className="rpt-h2">{nextSection()}. Executive Summary</h2>
          <p className="rpt-p">{purposeText} The key figures for the period are summarized in Table 1.</p>

          <div className="rpt-keep">
            <p className="rpt-caption rpt-caption--table"><strong>Table {nextTable()}.</strong> Summary of Key Figures</p>
            <table className="rpt-table rpt-table--keyfigures">
              <thead>
                <tr><th>Indicator</th><th className="rpt-num">Figure</th></tr>
              </thead>
              <tbody>
                <tr><td>Counterfeit currency incidents recorded</td><td className="rpt-num">{totalIncidents}</td></tr>
                <tr><td>Suspect banknotes reported (pieces)</td><td className="rpt-num">{totalPieces}</td></tr>
                <tr><td>Combined face value of suspect banknotes</td><td className="rpt-num">{formatPeso(suspectValue)}</td></tr>
                <tr><td>Cases confirmed counterfeit</td><td className="rpt-num">{confirmedCases}</td></tr>
                <tr><td>Cases pending or under review</td><td className="rpt-num">{openCases}</td></tr>
                <tr><td>Barangay with the most incidents</td><td className="rpt-num">{topBarangay || 'None'}</td></tr>
                <tr><td>Most reported denomination</td><td className="rpt-num">{topDenom || 'None'}</td></tr>
                {feedbackInScope ? (
                  <>
                    <tr><td>User feedback submissions received</td><td className="rpt-num">{totalFeedback}</td></tr>
                    <tr><td>Feedback classified as negative</td><td className="rpt-num">{negativeFeedback}</td></tr>
                  </>
                ) : null}
              </tbody>
            </table>
          </div>

          <p className="rpt-p">{incidentSummaryText}</p>
          {feedbackSummaryText ? <p className="rpt-p">{feedbackSummaryText}</p> : null}
          {annexSentence ? <p className="rpt-p">{annexSentence}</p> : null}
        </section>

        {showIncidentAnalysis ? (
          <section className="rpt-section">
            <h2 className="rpt-h2">{nextSection()}. Counterfeit Currency Incident Analysis</h2>
            <p className="rpt-p">
              This section analyzes the {spell(totalIncidents)} reported {plural(totalIncidents, 'incident')} according to case
              status, denomination of the suspect bills, place of incident, and barangay.
            </p>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">A. Status of Reported Cases</h3>
              <div className="rpt-keep">
                <p className="rpt-caption rpt-caption--table"><strong>Table {nextTable()}.</strong> Reported Cases by Status</p>
                <table className="rpt-table rpt-table--compact">
                  <thead>
                    <tr><th>Status</th><th className="rpt-num">No. of Cases</th><th className="rpt-num">Percentage</th></tr>
                  </thead>
                  <tbody>
                    {[
                      [STATUS_PENDING, 'Pending (for verification)'],
                      [STATUS_IN_REVIEW, 'In Review (for field inspection)'],
                      [STATUS_CLOSED, 'Closed'],
                    ].map(([key, label]) => (
                      <tr key={key}>
                        <td>{label}</td>
                        <td className="rpt-num">{statusCounts[key]}</td>
                        <td className="rpt-num">{pctOf(statusCounts[key], totalIncidents)}%</td>
                      </tr>
                    ))}
                    <tr className="rpt-total-row">
                      <td>Total</td>
                      <td className="rpt-num">{totalIncidents}</td>
                      <td className="rpt-num">100%</td>
                    </tr>
                  </tbody>
                </table>
              </div>
              <p className="rpt-p">{statusText}</p>
            </div>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">B. Denomination of Suspect Bills</h3>
              <figure className="rpt-figure">
                <ColumnChart
                  rows={denomDistribution.map((r) => ({ label: denomShort(r.label), value: r.pieces, pct: r.pct }))}
                  axisLabel="No. of pieces"
                />
                <figcaption className="rpt-caption"><strong>Figure {nextFigure()}.</strong> Suspect Banknotes by Denomination</figcaption>
                <p className="rpt-source">{sourceNote}</p>
              </figure>
              <p className="rpt-p">{denomNarrative(denomDistribution)}</p>
            </div>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">C. Place of Incident</h3>
              <figure className="rpt-figure">
                <HorizontalBarChart
                  rows={venueBreakdown.map((r) => ({ label: r.label, value: r.count, pct: r.pct }))}
                  axisLabel="No. of pieces"
                />
                <figcaption className="rpt-caption"><strong>Figure {nextFigure()}.</strong> Suspect Banknotes by Place of Incident</figcaption>
                <p className="rpt-source">{sourceNote}</p>
              </figure>
              <p className="rpt-p">{venueNarrative(venueBreakdown)}</p>
            </div>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">D. Barangays with Reported Incidents</h3>
              {barangayRows.length ? (
                <figure className="rpt-figure">
                  <HorizontalBarChart
                    rows={barangayRows.map((r) => ({ label: r.name, value: r.count, pct: pctOf(r.count, totalIncidents) }))}
                    axisLabel="No. of incidents"
                  />
                  <figcaption className="rpt-caption">
                    <strong>Figure {nextFigure()}.</strong> Incidents by Barangay{knownBarangays.length > 5 ? ' (Top 5)' : ''}
                  </figcaption>
                  <p className="rpt-source">{sourceNote}</p>
                </figure>
              ) : null}
              <p className="rpt-p">{barangayText}</p>
            </div>
          </section>
        ) : null}

        {showFeedbackAnalysis ? (
          <section className="rpt-section">
            <h2 className="rpt-h2">{nextSection()}. Assistive Application User Feedback Analysis</h2>
            <p className="rpt-p">
              This section summarizes the {spell(totalFeedback)} feedback {plural(totalFeedback, 'submission')} received from
              SonarSight application users during the period, according to sentiment, category, and the vision type
              reported by the user.
            </p>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">A. Sentiment of Feedback</h3>
              {scoredFeedback ? (
                <figure className="rpt-figure">
                  <DonutChart rows={sentimentRows} centerLabel={plural(scoredFeedback, 'response')} />
                  <figcaption className="rpt-caption"><strong>Figure {nextFigure()}.</strong> Feedback by Sentiment</figcaption>
                  <p className="rpt-source">{sourceNote}</p>
                </figure>
              ) : null}
              <p className="rpt-p">{sentimentText}</p>
            </div>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">B. Feedback Category</h3>
              <figure className="rpt-figure">
                <HorizontalBarChart
                  rows={categoryRows.map((r) => ({ label: r.label, value: r.count, pct: r.pct }))}
                  axisLabel="No. of submissions"
                  color="#2F6F4F"
                />
                <figcaption className="rpt-caption"><strong>Figure {nextFigure()}.</strong> Feedback by Category</figcaption>
                <p className="rpt-source">{sourceNote}</p>
              </figure>
              <p className="rpt-p">{categoryText}</p>
            </div>

            <div className="rpt-subsection">
              <h3 className="rpt-h3">C. Profile of Users by Vision Type</h3>
              <div className="rpt-keep">
                <p className="rpt-caption rpt-caption--table"><strong>Table {nextTable()}.</strong> Feedback Submissions by Vision Type</p>
                <table className="rpt-table rpt-table--compact">
                  <thead>
                    <tr><th>Vision Type</th><th className="rpt-num">No. of Submissions</th><th className="rpt-num">Percentage</th></tr>
                  </thead>
                  <tbody>
                    {visionRows.map((row) => (
                      <tr key={row.label}>
                        <td>{row.label}</td>
                        <td className="rpt-num">{row.count}</td>
                        <td className="rpt-num">{row.pct}%</td>
                      </tr>
                    ))}
                    <tr className="rpt-total-row">
                      <td>Total</td>
                      <td className="rpt-num">{totalFeedback}</td>
                      <td className="rpt-num">100%</td>
                    </tr>
                  </tbody>
                </table>
              </div>
              <p className="rpt-p">{visionText}</p>
            </div>
          </section>
        ) : null}

        <section className="rpt-section">
          <h2 className="rpt-h2">{nextSection()}. Recommendations</h2>
          <p className="rpt-p">In view of the foregoing, the following actions are respectfully recommended:</p>
          <ol className="rpt-list">
            {recommendations.map((item) => <li key={item}>{item}</li>)}
          </ol>
        </section>

        <p className="rpt-privacy">
          <strong>Data Privacy Notice.</strong> In compliance with Republic Act No. 10173 (Data Privacy Act of 2012),
          the names and contact details of reporters are not included in this report. Complete case records,
          investigator notes, and photographs are kept in the SonarSight Administrative Portal and may be accessed
          only by authorized personnel.
        </p>

        <div className="rpt-signoff rpt-keep">
          <p className="rpt-p">For the information and consideration of the Office.</p>
          <div className="rpt-signatories">
            <div className="rpt-signatory">
              <p className="rpt-signatory__label">Prepared by:</p>
              <p className="rpt-signatory__name">{hasNamedPreparer ? preparedBy : '\u00A0'}</p>
              <p className="rpt-signatory__role">Administrator, SonarSight Monitoring System</p>
              <p className="rpt-signatory__role">Persons with Disability Affairs Office</p>
            </div>
            <div className="rpt-signatory">
              <p className="rpt-signatory__label">Noted by:</p>
              <p className="rpt-signatory__name">{'\u00A0'}</p>
              <p className="rpt-signatory__role">Head of Office</p>
              <p className="rpt-signatory__role">Persons with Disability Affairs Office</p>
            </div>
          </div>
        </div>

        {hasIncidents ? (
          <section className="rpt-annex">
            <p className="rpt-annex__label">Annex {annexLetter('incidents')}</p>
            <h2 className="rpt-annex__title">Register of Counterfeit Currency Incidents</h2>
            <p className="rpt-annex__period">{reportingPeriod}</p>
            <table className="rpt-table rpt-table--register rpt-table--incidents">
              <thead>
                <tr>
                  <th className="rpt-col-no">No.</th>
                  <th className="rpt-col-case">Case No.</th>
                  <th className="rpt-col-date">Date Reported</th>
                  <th className="rpt-col-denom">Denomination</th>
                  <th className="rpt-col-place">Barangay / Place</th>
                  <th className="rpt-col-status">Status / Finding</th>
                  <th className="rpt-col-officer">Assigned Officer</th>
                </tr>
              </thead>
              <tbody>
                {sortedIncidents.map((row, index) => (
                  <tr key={row.id || row.case_number || index}>
                    <td className="rpt-col-no rpt-center">{index + 1}</td>
                    <td className="rpt-col-case">{row.case_number}</td>
                    <td className="rpt-col-date">{formatDateTime(row.created_at).date}</td>
                    <td className="rpt-col-denom">{formatItemsLine(row.items || [])}</td>
                    <td className="rpt-col-place">
                      {row.barangay || '—'}
                      <span className="rpt-cell-sub">{normalizeVenue(row.venue_type)}</span>
                    </td>
                    <td className="rpt-col-status">
                      {row.status || STATUS_PENDING}
                      <span className="rpt-cell-sub">{incidentFindingNote(row)}</span>
                    </td>
                    <td className="rpt-col-officer">{formatPrintAssignedOfficer(row)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="rpt-source">
              Total: {spell(totalIncidents)} {plural(totalIncidents, 'incident')}, {spell(totalPieces)} suspect {plural(totalPieces, 'banknote')}, {formatPeso(suspectValue)} combined face value.
            </p>
          </section>
        ) : null}

        {hasFeedback ? (
          <section className="rpt-annex">
            <p className="rpt-annex__label">Annex {annexLetter('feedback')}</p>
            <h2 className="rpt-annex__title">Log of Assistive Application User Feedback</h2>
            <p className="rpt-annex__period">{reportingPeriod}</p>
            <table className="rpt-table rpt-table--register rpt-table--feedback">
              <thead>
                <tr>
                  <th className="rpt-col-no">No.</th>
                  <th className="rpt-col-id">Report ID</th>
                  <th className="rpt-col-date">Date</th>
                  <th className="rpt-col-category">Category</th>
                  <th className="rpt-col-sentiment">Sentiment</th>
                  <th className="rpt-col-vision">Vision Type</th>
                  <th className="rpt-col-excerpt">Feedback (Excerpt)</th>
                </tr>
              </thead>
              <tbody>
                {sortedFeedback.map((row, index) => (
                  <tr key={row.id || index}>
                    <td className="rpt-col-no rpt-center">{index + 1}</td>
                    <td className="rpt-col-id">{feedbackReportId(row, index)}</td>
                    <td className="rpt-col-date">{feedbackDate(row)}</td>
                    <td className="rpt-col-category">{row.category || 'General'}</td>
                    <td className="rpt-col-sentiment">{row.tag || 'Unscored'}</td>
                    <td className="rpt-col-vision">{row.visionType || 'Not provided'}</td>
                    <td className="rpt-col-excerpt">{excerpt(row.summary)}</td>
                  </tr>
                ))}
              </tbody>
            </table>
            <p className="rpt-source">Total: {spell(totalFeedback)} feedback {plural(totalFeedback, 'submission')}.</p>
          </section>
        ) : null}
      </div>
    </div>
  );
}
