"use client";

import { useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";

const statuses = ["present", "absent", "late"] as const;
type Status = typeof statuses[number];
type RegisterRow = {
  enrollment_id: string;
  grade: string;
  section_name: string;
  display_name: string;
  status: Status | null;
  revision: number;
};
type Register = { date: string; slot: number; rows: RegisterRow[] };

export function TeacherAttendance({ client, schoolId, schoolName }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
}) {
  const [register, setRegister] = useState<Register>();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState("");

  async function load(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const data = new FormData(event.currentTarget);
    const date = String(data.get("date"));
    const slot = Number(data.get("slot"));
    setBusy(true);
    setRegister(undefined);
    setMessage("");
    try {
      const { data, error } = await client.rpc("get_teacher_attendance_register", {
        target_school_id: schoolId, target_date: date, target_slot: slot,
      });
      if (error) throw error;
      setRegister({ date, slot, rows: data ?? [] });
    } catch {
      setMessage("Could not load attendance. Check the date and try again.");
    } finally {
      setBusy(false);
    }
  }

  async function save(event: FormEvent<HTMLFormElement>, row: RegisterRow) {
    event.preventDefault();
    if (!register || busy) return;
    const form = new FormData(event.currentTarget);
    const status = String(form.get("status")) as Status;
    if (!statuses.includes(status) || status === row.status) return;
    const reason = String(form.get("reason") ?? "").trim();
    if (row.revision && !reason) {
      setMessage("Enter a reason to correct an existing mark.");
      return;
    }
    setBusy(true);
    setMessage("");
    try {
      const { data: revision, error } = await client.rpc("save_attendance_slot", {
        target_school_id: schoolId, target_enrollment_id: row.enrollment_id,
        target_date: register.date, target_slot: register.slot, new_status: status,
        expected_revision: row.revision, correction_reason: reason || null,
      });
      if (error?.code === "PT409") {
        setRegister(undefined);
        setMessage("Attendance changed. Reload the register before saving.");
        return;
      }
      if (error || typeof revision !== "number") throw error ?? new Error("Missing revision");
      setRegister({
        ...register,
        rows: register.rows.map(item => item.enrollment_id === row.enrollment_id
          ? { ...item, status, revision } : item),
      });
      setMessage(`Attendance saved for ${row.display_name}.`);
    } catch {
      setMessage("Could not confirm the save. Reload the register to check the mark.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label={`Attendance for ${schoolName}`}>
      <h3>Attendance for {schoolName}</h3>
      <form onSubmit={load} onChange={() => { setRegister(undefined); setMessage(""); }}>
        <label>Date <input type="date" name="date" required disabled={busy} /></label>{" "}
        <label>Attendance slot <input type="number" name="slot" min="0" max="99" step="1" defaultValue="0" required disabled={busy} /></label>{" "}
        <button disabled={busy}>Load register</button>
      </form>
      <p>Use 0 for Once Daily, 1 or 2 for Twice Daily, or the period number for Per Class.</p>
      {message && <p role="status">{message}</p>}
      {register?.rows.length === 0 && <p>No assigned students for this date and slot.</p>}
      {register?.rows.map(row => (
        <form key={`${row.enrollment_id}:${row.revision}`} onSubmit={event => void save(event, row)}>
          <p>Grade {row.grade}, Section {row.section_name} · {row.display_name}</p>
          <label>Status{" "}
            <select name="status" defaultValue={row.status ?? ""} required disabled={busy}>
              <option value="" disabled>Select status</option>
              {statuses.map(status => <option key={status} value={status}>{status}</option>)}
            </select>
          </label>{" "}
          {row.revision > 0 && <label>Correction reason{" "}
            <input name="reason" maxLength={500} disabled={busy} />
          </label>}{" "}
          <button disabled={busy}>Save mark</button>
        </form>
      ))}
    </section>
  );
}
