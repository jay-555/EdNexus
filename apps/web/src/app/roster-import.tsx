"use client";

import { useState } from "react";

type ImportIssue = { row: number; message: string };
type ImportResult = { applied: boolean; issues: ImportIssue[] };

export function RosterImport({ schoolId, schoolName, token }: {
  schoolId: string;
  schoolName: string;
  token: string;
}) {
  const [file, setFile] = useState<File>();
  const [busy, setBusy] = useState(false);
  const [previewed, setPreviewed] = useState(false);
  const [result, setResult] = useState<ImportResult>();
  const [error, setError] = useState("");

  async function submit(action: "preview" | "commit") {
    if (!file || busy) return;
    if (file.size > 256_000) {
      setError("Choose a CSV file under 256 KB.");
      return;
    }

    setBusy(true);
    setError("");
    setPreviewed(false);
    setResult(undefined);
    try {
      const response = await fetch(`/api/schools/${schoolId}/student-imports/${action}`, {
        method: "POST",
        headers: { Authorization: `Bearer ${token}`, "Content-Type": "text/csv" },
        body: file,
      });
      const data = await response.json();
      if (!response.ok) {
        setError(data.row ? `Row ${data.row} · ${data.error}` : data.error ?? "Import failed.");
        return;
      }
      setResult(data);
      setPreviewed(action === "preview" && data.issues.length === 0);
    } catch {
      setError(action === "commit"
        ? "Could not confirm the import. Preview the file again before retrying."
        : "Could not preview the file. Try again.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <section aria-label={`Roster import for ${schoolName}`}>
      <h3>Import roster for {schoolName}</h3>
      <p>Use a UTF-8 CSV with up to 500 students and the header below.</p>
      <p><code>admission_number,display_name,grade,section</code></p>
      <label>
        CSV file{" "}
        <input type="file" accept=".csv,text/csv" disabled={busy} onChange={event => {
          setFile(event.target.files?.[0]);
          setPreviewed(false);
          setError("");
          setResult(undefined);
        }} />
      </label>
      <p>
        <button type="button" disabled={!file || busy} onClick={() => void submit("preview")}>Preview</button>{" "}
        <button type="button" disabled={!previewed || busy} onClick={() => void submit("commit")}>Import students</button>
      </p>
      {busy && <p role="status">Processing CSV…</p>}
      {error && <p role="alert">{error}</p>}
      {previewed && <p role="status">Preview passed. Select Import students to apply this file.</p>}
      {result?.applied && <p role="status">Roster imported successfully.</p>}
      {!!result?.issues.length && (
        <ul aria-label="CSV issues">
          {result.issues.map(({ row, message }) => <li key={row}>Row {row} · {message}</li>)}
        </ul>
      )}
    </section>
  );
}
