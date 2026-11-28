"use client";

import { useEffect, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";

const modes = {
  per_class: "Per Class",
  once_daily: "Once Daily",
  twice_daily: "Twice Daily",
};

type Mode = keyof typeof modes;
type Section = {
  section_id: string;
  academic_year_id: string;
  academic_year: string;
  grade: string;
  section_name: string;
  attendance_mode: Mode;
  has_attendance: boolean;
};

export function AttendanceSettings({ client, schoolId, schoolName }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
}) {
  const [sections, setSections] = useState<Section[]>();
  const [error, setError] = useState("");
  const [reload, setReload] = useState(0);
  const [loading, setLoading] = useState(true);

  useEffect(() => {
    const controller = new AbortController();

    async function load() {
      setLoading(true);
      setError("");
      try {
        const { data, error } = await client.rpc("list_section_attendance_modes", {
          target_school_id: schoolId,
        }).abortSignal(controller.signal);
        if (error) throw error;
        if (!controller.signal.aborted) setSections(data ?? []);
      } catch {
        if (!controller.signal.aborted) setError("Could not load section settings.");
      } finally {
        if (!controller.signal.aborted) setLoading(false);
      }
    }

    void load();
    return () => controller.abort();
  }, [client, schoolId, reload]);

  return (
    <section aria-label={`Attendance settings for ${schoolName}`}>
      <h3>Attendance settings for {schoolName}</h3>
      {loading && <p role="status">Loading sections…</p>}
      {error && <p role="alert">{error}{" "}
        <button type="button" onClick={() => setReload(value => value + 1)}>Retry</button>
      </p>}
      {!loading && !error && sections?.length === 0 && <p>No sections configured.</p>}
      {!loading && !error && sections?.map(section => (
        <SectionMode key={`${section.academic_year_id}:${section.section_id}`}
          client={client} schoolId={schoolId} section={section} />
      ))}
    </section>
  );
}

function SectionMode({ client, schoolId, section }: {
  client: SupabaseClient;
  schoolId: string;
  section: Section;
}) {
  const [savedMode, setSavedMode] = useState(section.attendance_mode);
  const [mode, setMode] = useState(savedMode);
  const [locked, setLocked] = useState(section.has_attendance);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");

  async function save(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (locked || busy || mode === savedMode) return;

    setBusy(true);
    setMessage("");
    try {
      const { error } = await client.rpc("set_section_attendance_mode", {
        target_school_id: schoolId,
        target_year_id: section.academic_year_id,
        target_section_id: section.section_id,
        new_mode: mode,
      });
      if (error?.code === "PT409") {
        setLocked(true);
        setMode(savedMode);
        setMessage("Attendance has been recorded. Reload the page to see the saved mode.");
      } else if (error) {
        setMessage("Could not save attendance type. Try again.");
      } else {
        setSavedMode(mode);
        setMessage("Attendance type saved.");
      }
    } catch {
      setMessage("Could not confirm the save. Reload the page to check the saved mode.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <form onSubmit={save}>
      <p>
        <label>
          Grade {section.grade}, Section {section.section_name} ({section.academic_year}) · Attendance type{" "}
          <select value={mode} disabled={busy || locked} onChange={event => {
            setMode(event.target.value as Mode);
            setMessage("");
          }}>
            {Object.entries(modes).map(([value, label]) => <option key={value} value={value}>{label}</option>)}
          </select>
        </label>{" "}
        <button disabled={busy || locked || mode === savedMode}>{busy ? "Saving…" : "Save"}</button>
      </p>
      {locked && !message && <p>Attendance type is locked because marks exist for this section.</p>}
      {message && <p role="status">{message}</p>}
    </form>
  );
}
