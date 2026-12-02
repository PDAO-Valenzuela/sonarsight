import { useEffect, useMemo, useRef, useState } from 'react';
import {
  ChevronLeft,
  ChevronRight,
  Phone,
  Plus,
  Trash01,
  User01,
  XClose,
} from '@untitledui/icons';
import { DenominationPills } from '../components/DenominationBadge';
import ReportDescriptionBlock from '../components/ReportDescriptionBlock';
import { Alert } from '@/components/ui/Alert';
import { ConfirmDialog } from '@/components/ui/ConfirmDialog';
import { FileDropZone } from '@/components/ui/FileDropZone';
import { FilterSelect } from '@/components/ui/FilterSelect';
import { ProgressSteps } from '@/components/ui/ProgressSteps';
import { Badge } from '@/components/ui/base/badges/badges';
import { Button } from '@/components/ui/base/buttons/button';
import {
  buildTimeline,
  CASE_RIBBON_STAGES,
  FINDING_OPTIONS,
  formatDateTime,
  inferFinding,
  parseCaseDocket,
  serializeCaseDocket,
  STATUS_CLOSED,
  STATUS_IN_REVIEW,
  STATUS_PENDING,
} from '../lib/counterfeitIncidents';

const LEFT_TABS = [
  { id: 'profile', label: 'Incident' },
  { id: 'evidence', label: 'Evidence' },
];

const selectClass = 'rounded-lg border border-primary bg-primary px-3 py-2 text-sm text-primary shadow-xs';
const textareaClass = `${selectClass} mt-1 min-h-[100px] w-full py-2.5`;

const statusBadgeColor = (status) => {
  if (status === STATUS_PENDING) return 'warning';
  if (status === STATUS_IN_REVIEW) return 'blue';
  if (status === STATUS_CLOSED) return 'success';
  return 'gray';
};

const FINDING_SELECT_ITEMS = FINDING_OPTIONS.map((option) => ({ id: option, label: option }));

// Match the database column limits so text is never silently cut off on save.
const OFFICER_MAX_LENGTH = 80;
const ASSESSMENT_MAX_LENGTH = 4000;
const NOTE_MAX_LENGTH = 2000;
const PHOTO_MAX_BYTES = 5 * 1024 * 1024;
const PHOTO_MAX_COUNT = 10;

export default function CaseDetailView({ incident, incidents = [], onBack, onSave, onSelectCase }) {
  const docket = useMemo(() => parseCaseDocket(incident.investigation_findings), [incident.investigation_findings]);
  const [status, setStatus] = useState(() => incident.status);
  const [finding, setFinding] = useState(() => inferFinding(incident.status, docket, incident));
  const [assignedOfficer, setAssignedOfficer] = useState(incident.assigned_officer || '');
  const [notes, setNotes] = useState(docket.notes);
  const [timelineExtra, setTimelineExtra] = useState(docket.timeline);
  const [assessment, setAssessment] = useState(docket.assessment);
  const [slip, setSlip] = useState(incident.transmittal_slip || '');
  const [photos, setPhotos] = useState(incident.photos || docket.photos || []);
  const [lightbox, setLightbox] = useState(null);
  const [error, setError] = useState('');
  const [saving, setSaving] = useState(false);
  const [leftTab, setLeftTab] = useState('profile');
  const [rightTab, setRightTab] = useState('timeline');
  const [noteOpen, setNoteOpen] = useState(false);
  const [noteDraft, setNoteDraft] = useState('');
  const [toast, setToast] = useState('');
  const [toastTone, setToastTone] = useState('warning');
  const [pendingConfirm, setPendingConfirm] = useState(null);
  const viewedCaseId = useRef(incident.id);
  const headingRef = useRef(null);
  const statusRef = useRef(incident.status);

  useEffect(() => {
    if (!toast) return undefined;
    const timer = window.setTimeout(() => setToast(''), 3500);
    return () => window.clearTimeout(timer);
  }, [toast]);

  useEffect(() => {
    headingRef.current?.focus();
  }, [incident.id]);

  useEffect(() => {
    if (!noteOpen && lightbox == null) return undefined;
    const onKey = (event) => {
      if (event.key !== 'Escape') return;
      if (lightbox != null) setLightbox(null);
      else setNoteOpen(false);
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [noteOpen, lightbox]);

  useEffect(() => {
    const next = parseCaseDocket(incident.investigation_findings);
    const caseChanged = viewedCaseId.current !== incident.id;
    setStatus((prev) => {
      if (!caseChanged && prev === STATUS_IN_REVIEW && incident.status === STATUS_PENDING) {
        statusRef.current = prev;
        return prev;
      }
      const resolved = incident.status;
      statusRef.current = resolved;
      return resolved;
    });
    setFinding(inferFinding(incident.status, next, incident));
    setAssignedOfficer(incident.assigned_officer || '');
    setNotes(next.notes);
    setTimelineExtra(next.timeline);
    setAssessment(next.assessment);
    setSlip(incident.transmittal_slip || '');
    setError('');
    if (caseChanged && incident.status === STATUS_PENDING) setLeftTab('profile');
    const incoming = (Array.isArray(incident.photos) && incident.photos.length)
      ? incident.photos
      : (next.photos || []);
    if (caseChanged) {
      viewedCaseId.current = incident.id;
      setPhotos(incoming);
    }
  }, [incident]);

  const index = Math.max(0, incidents.findIndex((row) => row.id === incident.id));
  const total = incidents.length || 1;
  const stageIndex = Math.max(0, CASE_RIBBON_STAGES.indexOf(status));
  const caseItems = incident.items || [];

  const packDocket = (extra = {}) => serializeCaseDocket({
    notes: extra.notes ?? notes,
    timeline: extra.timeline ?? timelineExtra,
    assessment: extra.assessment ?? assessment,
    finding: extra.finding ?? finding,
    items: extra.items ?? caseItems,
    photos: extra.photos ?? photos,
  });

  const persist = async (overrides = {}, extraNotes = notes, extraTimeline = timelineExtra, extraAssessment = assessment, extraFinding = finding, extraPhotos = photos) => {
    setSaving(true);
    setError('');
    if (overrides.status) {
      setStatus(overrides.status);
      statusRef.current = overrides.status;
    }
    try {
      const officer = (overrides.assigned_officer ?? assignedOfficer).trim();
      const packedFindings = overrides.investigation_findings || packDocket({
        notes: extraNotes,
        timeline: extraTimeline,
        assessment: extraAssessment,
        finding: extraFinding,
        items: caseItems,
        photos: extraPhotos,
      });
      // Only send status when the caller is intentionally changing it. Field
      // blur / note / photo saves must not race-overwrite a concurrent Close.
      const body = {
        assigned_officer: officer,
        ...overrides,
        investigation_findings: packedFindings,
      };
      if (overrides.status) {
        body.status = overrides.status;
      } else {
        delete body.status;
      }
      delete body.photos;
      delete body.status_updated_at;
      if (overrides.transmittal_slip != null) setSlip(overrides.transmittal_slip);
      if (packedFindings) {
        const parsed = parseCaseDocket(packedFindings);
        setNotes(parsed.notes);
        setTimelineExtra(parsed.timeline);
        setAssessment(parsed.assessment);
        if (parsed.finding) setFinding(parsed.finding);
        if (parsed.photos?.length) setPhotos(parsed.photos);
        if (parsed.finding) body.finding = parsed.finding;
      }
      await onSave(incident, body);
    } catch (err) {
      if (overrides.status) {
        const rollback = incident.status || STATUS_IN_REVIEW;
        setStatus(rollback);
        statusRef.current = rollback;
      }
      setError(err.message || 'Unable to save changes.');
      setToastTone('warning');
      setToast(err.message || 'Unable to save changes.');
    } finally {
      setSaving(false);
    }
  };

  const logStatus = async (nextStatus, label, extras = {}) => {
    const closeFinding = extras.finding ?? finding;
    const closeOfficer = (extras.assignedOfficer ?? assignedOfficer).trim();
    if (nextStatus === STATUS_CLOSED && (!closeFinding || !closeOfficer)) {
      setToastTone('warning');
      setToast('Select a finding and assigned officer before closing.');
      setLeftTab('evidence');
      return;
    }
    if (closeFinding && closeFinding !== finding) setFinding(closeFinding);
    if (closeOfficer && closeOfficer !== assignedOfficer) setAssignedOfficer(closeOfficer);
    const event = {
      id: crypto.randomUUID(),
      label: label || nextStatus,
      at: new Date().toISOString(),
      detail: `Status set to ${nextStatus}`,
    };
    const nextTimeline = [...timelineExtra, event];
    setStatus(nextStatus);
    statusRef.current = nextStatus;
    setTimelineExtra(nextTimeline);
    await persist({
      status: nextStatus,
      assigned_officer: closeOfficer || assignedOfficer.trim(),
      finding: closeFinding || finding || undefined,
      investigation_findings: packDocket({
        timeline: nextTimeline,
        finding: closeFinding || finding,
      }),
    }, notes, nextTimeline, assessment, closeFinding || finding);
  };

  const saveFinding = async (nextFinding) => {
    setFinding(nextFinding);
    await persist({
      investigation_findings: packDocket({ finding: nextFinding }),
    }, notes, timelineExtra, assessment, nextFinding);
  };

  const applyPhotoUrls = (urls) => {
    setPhotos((prev) => {
      const next = [
        ...prev,
        ...urls.filter(Boolean).map((url) => ({
          id: crypto.randomUUID(),
          url,
        })),
      ];
      persist({}, notes, timelineExtra, assessment, finding, next);
      return next;
    });
  };

  const readPhotos = (fileList) => {
    const all = Array.from(fileList || []);
    const notImages = all.filter((file) => !file.type.startsWith('image/'));
    const tooLarge = all.filter((file) => file.type.startsWith('image/') && file.size > PHOTO_MAX_BYTES);
    let files = all.filter((file) => file.type.startsWith('image/') && file.size <= PHOTO_MAX_BYTES);
    const slotsLeft = Math.max(0, PHOTO_MAX_COUNT - photos.length);
    const overLimit = files.length > slotsLeft;
    files = files.slice(0, slotsLeft);

    const problems = [];
    if (notImages.length) {
      problems.push(`${notImages.map((file) => file.name).join(', ')} ${notImages.length === 1 ? 'is' : 'are'} not an image`);
    }
    if (tooLarge.length) {
      problems.push(`${tooLarge.map((file) => file.name).join(', ')} ${tooLarge.length === 1 ? 'is' : 'are'} larger than 5 MB`);
    }
    if (overLimit) problems.push(`a case can hold at most ${PHOTO_MAX_COUNT} photos`);
    if (problems.length) {
      setToastTone('warning');
      setToast(`Some files were not added: ${problems.join('; ')}.`);
    }
    if (!files.length) return;
    Promise.all(files.map((file) => new Promise((resolve, reject) => {
      const reader = new FileReader();
      reader.onload = () => resolve(String(reader.result || ''));
      reader.onerror = () => reject(reader.error);
      reader.readAsDataURL(file);
    }))).then(applyPhotoUrls).catch(() => {
      setToastTone('warning');
      setToast('Unable to read one or more image files.');
    });
  };

  const removePhoto = (id) => {
    setPhotos((prev) => {
      const next = prev.filter((photo) => photo.id !== id);
      persist({}, notes, timelineExtra, assessment, finding, next);
      return next;
    });
  };

  const addNote = async () => {
    const text = noteDraft.trim().slice(0, NOTE_MAX_LENGTH);
    if (!text) return;
    const nextNotes = [...notes, {
      id: crypto.randomUUID(),
      text,
      created_at: new Date().toISOString(),
      author: 'Intake Officer',
    }];
    setNotes(nextNotes);
    setNoteDraft('');
    setNoteOpen(false);
    await persist({
      investigation_findings: packDocket({ notes: nextNotes }),
    }, nextNotes, timelineExtra, assessment, finding);
  };

  const timeline = buildTimeline({
    ...incident,
    assigned_officer: assignedOfficer,
    transmittal_slip: slip,
    status,
    finding,
    investigation_findings: packDocket(),
  });

  const goRelative = (delta) => {
    if (!onSelectCase || !incidents.length) return;
    const nextIndex = Math.min(total - 1, Math.max(0, index + delta));
    onSelectCase(incidents[nextIndex]);
  };

  const isPending = status === STATUS_PENDING;
  const isClosed = status === STATUS_CLOSED;
  const locked = isClosed;

  const selectLeftTab = (tabId) => {
    if (tabId === 'evidence' && isPending) {
      setToastTone('warning');
      setToast('Start review to add findings and evidence.');
      return;
    }
    setLeftTab(tabId);
  };

  const handleBeginReview = async () => {
    setStatus(STATUS_IN_REVIEW);
    statusRef.current = STATUS_IN_REVIEW;
    setLeftTab('evidence');
    setToastTone('success');
    setToast('Review started.');
    await logStatus(STATUS_IN_REVIEW, 'Begin Review');
  };

  const requestCloseCase = () => {
    const officer = assignedOfficer.trim();
    if (!finding || !officer) {
      setToastTone('warning');
      setToast('Select a finding and assigned officer before closing.');
      setLeftTab('evidence');
      return;
    }
    // Capture values at confirm-open time so a blur save cannot clear them mid-dialog.
    setPendingConfirm({ kind: 'close', finding, assignedOfficer: officer });
  };

  const handleConfirmAction = async () => {
    const action = pendingConfirm;
    setPendingConfirm(null);
    if (!action) return;
    if (action.kind === 'close') {
      await logStatus(STATUS_CLOSED, 'Close Case', {
        finding: action.finding,
        assignedOfficer: action.assignedOfficer,
      });
      if (statusRef.current === STATUS_CLOSED) {
        setToastTone('success');
        setToast('Case closed.');
      }
    } else if (action.kind === 'reopen') {
      await logStatus(STATUS_IN_REVIEW, 'Reopen Case');
    } else if (action.kind === 'removePhoto') {
      removePhoto(action.photoId);
    }
  };

  const primaryAction = status === STATUS_PENDING ? (
    <Button color="primary" size="md" onClick={handleBeginReview}>
      Begin Review
    </Button>
  ) : status === STATUS_IN_REVIEW ? (
    <Button color="primary" size="md" isDisabled={saving} onClick={requestCloseCase}>
      Close Case
    </Button>
  ) : (
    <Button color="secondary" size="md" isDisabled={saving} onClick={() => setPendingConfirm({ kind: 'reopen' })}>
      Reopen Case
    </Button>
  );

  const caseId = incident.case_number;

  const confirmCopy = pendingConfirm?.kind === 'close'
    ? {
      title: `Close case ${caseId}?`,
      description: `Finding: ${pendingConfirm.finding || finding}. Officer: ${pendingConfirm.assignedOfficer || assignedOfficer.trim()}. The case will be locked.`,
      confirmLabel: 'Close Case',
      confirmColor: 'primary',
    }
    : pendingConfirm?.kind === 'reopen'
      ? {
        title: `Reopen case ${caseId}?`,
        description: 'The case will return to In Review.',
        confirmLabel: 'Reopen Case',
        confirmColor: 'primary',
      }
      : {
        title: 'Remove this evidence photo?',
        description: 'The photo will be deleted from this case and cannot be recovered.',
        confirmLabel: 'Remove Photo',
        confirmColor: 'primary-destructive',
      };

  return (
    <div className="space-y-5">
      <div className="no-print space-y-5">
        <div className="mb-3 flex w-full flex-wrap items-center justify-between gap-3">
          <Button color="secondary" size="sm" iconLeading={ChevronLeft} onClick={onBack}>
            Back
          </Button>
          <div className="inline-flex overflow-hidden rounded-lg border border-secondary shadow-xs">
            <Button
              color="secondary"
              size="sm"
              iconLeading={ChevronLeft}
              className="rounded-none border-0 shadow-none ring-0"
              onClick={() => goRelative(-1)}
              isDisabled={index <= 0}
              aria-label="Previous case"
            />
            <span className="pointer-events-none inline-flex items-center border-x border-secondary bg-primary px-3 text-xs font-medium text-secondary">
              <span aria-hidden="true">{index + 1}/{total}</span>
              <span className="sr-only">Case {index + 1} of {total}</span>
            </span>
            <Button
              color="secondary"
              size="sm"
              iconLeading={ChevronRight}
              className="rounded-none border-0 shadow-none ring-0"
              onClick={() => goRelative(1)}
              isDisabled={index >= total - 1}
              aria-label="Next case"
            />
          </div>
        </div>

        <div className="mb-4 flex w-full flex-col gap-3 sm:flex-row sm:items-center sm:justify-between">
          <div className="flex min-w-0 flex-wrap items-center gap-3">
            <h1 ref={headingRef} tabIndex={-1} className="font-display text-display-xs font-semibold text-primary outline-none">Case # {caseId}</h1>
            <Badge type="pill-color" color={statusBadgeColor(status)} size="sm">
              {status}
            </Badge>
          </div>
          <div className="flex flex-wrap items-center gap-2">
            {primaryAction}
          </div>
        </div>

        <div className="mb-4 flex w-full justify-center py-2">
          <ProgressSteps steps={CASE_RIBBON_STAGES} activeIndex={stageIndex} />
        </div>

        {error ? <Alert tone="error">{error}</Alert> : null}

        <div className="flex flex-col gap-5 lg:flex-row">
          <section className="min-w-0 rounded-2xl border border-secondary bg-primary shadow-xs lg:w-[70%]">
            <div className="flex gap-1 overflow-x-auto border-b border-secondary px-3 pt-3" role="tablist" aria-label="Case sections">
              {LEFT_TABS.map((tab) => {
                const gated = tab.id === 'evidence' && isPending;
                const selected = leftTab === tab.id;
                return (
                  <button
                    key={tab.id}
                    type="button"
                    role="tab"
                    id={`case-tab-${tab.id}`}
                    aria-selected={selected}
                    aria-controls={`case-panel-${tab.id}`}
                    aria-disabled={gated}
                    className={`whitespace-nowrap rounded-t-lg px-3 py-2 text-sm ${selected ? 'border-b-2 border-brand font-semibold text-brand-secondary' : 'text-tertiary'} ${gated ? 'opacity-40' : ''}`}
                    onClick={() => selectLeftTab(tab.id)}
                  >
                    {tab.label}
                    {gated ? <span className="sr-only">, unavailable until review starts</span> : null}
                  </button>
                );
              })}
            </div>
            <div
              className="p-5"
              role="tabpanel"
              id={`case-panel-${leftTab}`}
              aria-labelledby={`case-tab-${leftTab}`}
            >
              {leftTab === 'profile' && (
                <div className="space-y-5">
                  <div className="grid gap-3 sm:grid-cols-2 lg:grid-cols-4">
                    <div>
                      <p className="text-xs font-medium text-tertiary">Denomination</p>
                      <div className="mt-1"><DenominationPills items={caseItems} /></div>
                    </div>
                    <div>
                      <p className="text-xs font-medium text-tertiary">Barangay</p>
                      <p className="mt-1 text-sm font-medium text-primary">{incident.barangay}</p>
                    </div>
                    <div>
                      <p className="text-xs font-medium text-tertiary">When</p>
                      <p className="mt-1 text-sm font-medium text-primary">{incident.when_happened || 'Not specified'}</p>
                    </div>
                    <div>
                      <p className="text-xs font-medium text-tertiary">Vision type</p>
                      <p className="mt-1 text-sm font-medium text-primary">{incident.vision_type || 'Not provided'}</p>
                    </div>
                    <div>
                      <p className="text-xs font-medium text-tertiary">Venue type</p>
                      <p className="mt-1 text-sm font-medium text-primary">{incident.venue_type}</p>
                    </div>
                    <div className="sm:col-span-1 lg:col-span-2">
                      <p className="text-xs font-medium text-tertiary">Place name</p>
                      <p className="mt-1 text-sm font-medium text-primary">
                        {incident.source_location && incident.source_location !== 'Not provided'
                          ? incident.source_location
                          : 'Not specified'}
                      </p>
                    </div>
                    {incident.reporter_updated ? (
                      <div>
                        <p className="text-xs font-medium text-tertiary">Reporter update</p>
                        <p className="mt-1 text-sm font-medium text-primary">Updated by reporter</p>
                      </div>
                    ) : null}
                  </div>
                  {photos.length > 0 ? (
                    <div>
                      <p className="text-xs font-medium text-tertiary">Reporter photo</p>
                      <div className="mt-2 grid grid-cols-2 gap-3 sm:grid-cols-3">
                        {photos.map((photo, idx) => (
                          <button
                            key={photo.id}
                            type="button"
                            className="aspect-square overflow-hidden rounded-xl border border-secondary bg-secondary"
                            aria-label={`View reporter photo ${idx + 1}`}
                            onClick={() => setLightbox(idx)}
                          >
                            <img src={photo.url} alt={`Reporter photo ${idx + 1}`} className="h-full w-full object-cover" />
                          </button>
                        ))}
                      </div>
                    </div>
                  ) : null}
                  <ReportDescriptionBlock
                    title="Description"
                    text={incident.suspected_reason}
                    emptyLabel="No description provided."
                  />
                  {incident.is_anonymous ? (
                    <div className="rounded-xl border border-secondary bg-primary p-4">
                      <p className="inline-flex items-center gap-2 text-sm font-medium text-primary">
                        <User01 className="size-4 text-fg-quaternary" aria-hidden="true" /> Anonymous report
                      </p>
                    </div>
                  ) : (
                    <div className="grid gap-4 rounded-xl border border-secondary p-4 sm:grid-cols-2">
                      <div>
                        <p className="text-xs font-medium text-tertiary">Name</p>
                        <p className="mt-1 text-sm font-medium text-primary">{incident.reporter_name || '—'}</p>
                      </div>
                      <div>
                        <p className="text-xs font-medium text-tertiary">Phone</p>
                        {incident.contact_phone ? (
                          <a className="mt-1 inline-flex items-center gap-1.5 text-sm font-medium text-brand-secondary underline" href={`tel:${incident.contact_phone}`}>
                            <Phone className="size-3.5" aria-hidden="true" /> {incident.contact_phone}
                          </a>
                        ) : <p className="mt-1 text-sm text-primary">—</p>}
                      </div>
                    </div>
                  )}
                </div>
              )}
              {leftTab === 'evidence' && !isPending && (
                <div className="space-y-4">
                  <FilterSelect
                    label="Finding *"
                    value={finding}
                    placeholder="Select finding…"
                    items={FINDING_SELECT_ITEMS}
                    isDisabled={locked}
                    onChange={saveFinding}
                  />
                  <label className="block">
                    <span className="text-xs font-medium text-secondary">Assigned Officer <span className="text-error-primary">*</span></span>
                    <input
                      className={`${selectClass} mt-1 h-10 w-full`}
                      value={assignedOfficer}
                      disabled={locked}
                      maxLength={OFFICER_MAX_LENGTH}
                      required
                      onChange={(e) => setAssignedOfficer(e.target.value)}
                      onBlur={() => { if (!locked) persist(); }}
                      placeholder="Officer name"
                    />
                  </label>
                  <label className="block">
                    <span className="text-xs font-medium text-secondary">Assessment</span>
                    <textarea
                      className={textareaClass}
                      rows={4}
                      value={assessment}
                      disabled={locked}
                      maxLength={ASSESSMENT_MAX_LENGTH}
                      onChange={(e) => setAssessment(e.target.value)}
                      onBlur={() => { if (!locked) persist(); }}
                      placeholder="Findings and action taken"
                    />
                    <span className="mt-1 block text-right text-xs text-quaternary">
                      {assessment.length}/{ASSESSMENT_MAX_LENGTH}
                    </span>
                  </label>
                  <div>
                    <p className="text-xs font-medium text-secondary">Photos</p>
                    <div className="mt-2 grid grid-cols-2 gap-3 sm:grid-cols-3 lg:grid-cols-4">
                      {photos.map((photo, idx) => (
                        <div key={photo.id} className="relative aspect-square overflow-hidden rounded-xl border border-secondary bg-secondary">
                          <button
                            type="button"
                            className="h-full w-full"
                            aria-label={`View evidence photo ${idx + 1}`}
                            onClick={() => setLightbox(idx)}
                          >
                            <img src={photo.url} alt={`Evidence ${idx + 1}`} className="h-full w-full object-cover" />
                          </button>
                          {!locked && (
                            <Button
                              color="secondary"
                              size="sm"
                              iconLeading={Trash01}
                              className="absolute right-1.5 top-1.5"
                              onClick={() => setPendingConfirm({ kind: 'removePhoto', photoId: photo.id })}
                              aria-label="Remove photo"
                            />
                          )}
                        </div>
                      ))}
                    </div>
                    {!locked && (
                      <FileDropZone
                        className="mt-3"
                        accept="image/*"
                        multiple
                        onFiles={readPhotos}
                        label="Upload photos"
                        hint={`PNG or JPG, 5 MB each, up to ${PHOTO_MAX_COUNT}`}
                      />
                    )}
                  </div>
                  {saving && <p className="text-xs text-tertiary" role="status">Saving…</p>}
                </div>
              )}
            </div>
          </section>

          <aside className="rounded-2xl border border-secondary bg-primary shadow-xs lg:w-[30%]">
            <div className="flex gap-1 border-b border-secondary px-3 pt-3" role="tablist" aria-label="Case activity">
              {['timeline', 'notes'].map((tab) => (
                <button
                  key={tab}
                  type="button"
                  role="tab"
                  aria-selected={rightTab === tab}
                  className={`rounded-t-lg px-3 py-2 text-sm capitalize ${rightTab === tab ? 'border-b-2 border-brand font-semibold text-primary' : 'text-tertiary'}`}
                  onClick={() => setRightTab(tab)}
                >
                  {tab}
                </button>
              ))}
            </div>
            <div className="p-4">
              {rightTab === 'timeline' && (
                <ol className="relative space-y-4 border-l border-secondary pl-4">
                  {timeline.map((event, idx) => {
                    const stamp = formatDateTime(event.at);
                    return (
                      <li key={`${event.id}-${event.label}-${event.at}-${idx}`}>
                        <span className="absolute -left-[5px] mt-1.5 size-2.5 rounded-full bg-fg-quaternary" aria-hidden="true" />
                        <p className="text-sm font-medium text-primary">{event.label}</p>
                        {event.detail && <p className="text-xs text-tertiary">{event.detail}</p>}
                        <p className="text-xs text-quaternary">{stamp.date} · {stamp.time}</p>
                      </li>
                    );
                  })}
                </ol>
              )}
              {rightTab === 'notes' && (
                <div className="space-y-3">
                  <Button
                    color="secondary"
                    size="sm"
                    iconLeading={Plus}
                    isDisabled={locked}
                    onClick={() => setNoteOpen(true)}
                  >
                    Add Note
                  </Button>
                  {notes.length === 0 && <p className="text-sm text-tertiary">No investigator notes yet.</p>}
                  {notes.map((note) => {
                    const stamp = formatDateTime(note.created_at);
                    return (
                      <article key={note.id} className="rounded-xl border border-secondary bg-secondary p-3">
                        <p className="text-sm text-primary">{note.text}</p>
                        <p className="mt-1 text-xs text-tertiary">{note.author} · {stamp.date} {stamp.time}</p>
                      </article>
                    );
                  })}
                </div>
              )}
            </div>
          </aside>
        </div>
      </div>

      {toast ? (
        <div className="no-print fixed bottom-5 right-5 z-50 max-w-sm">
          <Alert tone={toastTone === 'success' ? 'success' : 'warning'}>{toast}</Alert>
        </div>
      ) : null}

      {noteOpen && (
        <div className="no-print fixed inset-0 z-50 flex items-center justify-center bg-overlay/70 p-4">
          <div
            role="dialog"
            aria-modal="true"
            aria-labelledby="investigator-note-title"
            className="w-full max-w-md rounded-2xl border border-secondary bg-primary p-5 shadow-xl"
          >
            <h3 id="investigator-note-title" className="font-display text-base font-semibold text-primary">Add note</h3>
            <textarea
              className={`${textareaClass} mt-3`}
              value={noteDraft}
              maxLength={NOTE_MAX_LENGTH}
              onChange={(e) => setNoteDraft(e.target.value)}
              aria-label="Investigator note"
              placeholder="Observation or follow-up"
            />
            <p className="mt-1 text-right text-xs text-quaternary">{noteDraft.length}/{NOTE_MAX_LENGTH}</p>
            <div className="mt-4 flex justify-end gap-2">
              <Button color="secondary" size="sm" onClick={() => setNoteOpen(false)}>Cancel</Button>
              <Button color="primary" size="sm" isDisabled={!noteDraft.trim()} onClick={addNote}>Save note</Button>
            </div>
          </div>
        </div>
      )}

      {lightbox != null && photos[lightbox] && (
        <div className="no-print fixed inset-0 z-50 flex items-center justify-center bg-overlay/80 p-4" onClick={() => setLightbox(null)}>
          <div
            role="dialog"
            aria-modal="true"
            aria-label={`Evidence photo ${lightbox + 1} of ${photos.length}`}
            className="relative max-h-[90vh] max-w-4xl"
            onClick={(e) => e.stopPropagation()}
          >
            <img src={photos[lightbox].url} alt="Evidence preview" className="max-h-[82vh] rounded-xl object-contain" />
            <Button
              color="secondary"
              size="sm"
              iconLeading={XClose}
              className="absolute -right-2 -top-2"
              onClick={() => setLightbox(null)}
              aria-label="Close preview"
            />
            {photos.length > 1 && (
              <>
                <Button
                  color="secondary"
                  size="sm"
                  iconLeading={ChevronLeft}
                  className="absolute left-0 top-1/2 -translate-y-1/2"
                  aria-label="Previous photo"
                  onClick={() => setLightbox((i) => (i + photos.length - 1) % photos.length)}
                />
                <Button
                  color="secondary"
                  size="sm"
                  iconLeading={ChevronRight}
                  className="absolute right-0 top-1/2 -translate-y-1/2"
                  aria-label="Next photo"
                  onClick={() => setLightbox((i) => (i + 1) % photos.length)}
                />
              </>
            )}
          </div>
        </div>
      )}

      <ConfirmDialog
        isOpen={Boolean(pendingConfirm)}
        title={confirmCopy.title}
        description={confirmCopy.description}
        confirmLabel={confirmCopy.confirmLabel}
        confirmColor={confirmCopy.confirmColor}
        cancelLabel="Cancel"
        onCancel={() => setPendingConfirm(null)}
        onConfirm={handleConfirmAction}
      />
    </div>
  );
}
