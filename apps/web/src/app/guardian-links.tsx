"use client";

import { useState, type FormEvent } from "react";

type Guardian = { userId: string };

export function GuardianLinks({ schoolId, schoolName, token }: {
  schoolId: string;
  schoolName: string;
  token: string;
}) {
  const [studentId, setStudentId] = useState("");
  const [guardianId, setGuardianId] = useState("");
  const [guardians, setGuardians] = useState<Guardian[]>();
  const [status, setStatus] = useState("");
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  async function updateLinks(method: "GET" | "PUT" | "DELETE", target?: string) {
    if (busy) return;
    const query = new URLSearchParams({ schoolId, studentId: studentId.trim() });
    if (target) query.set("guardianId", target.trim());

    setBusy(true);
    setStatus("");
    setError("");
    setGuardians(undefined);
    try {
      const response = await fetch(`/api/guardian-links?${query}`, {
        method,
        headers: { Authorization: `Bearer ${token}` },
        cache: "no-store",
      });
      const payload = await response.json();
      if (!response.ok) {
        setError(payload.error ?? "Could not manage guardian links.");
        return;
      }
      if (!Array.isArray(payload.guardians)) throw new Error("Missing guardian links");
      setGuardians(payload.guardians);
      if (method === "PUT") {
        setGuardianId("");
        setStatus("Guardian linked.");
      }
      if (method === "DELETE") setStatus("Guardian unlinked.");
    } catch {
      setError("Could not confirm the result. Load guardian links again.");
    } finally {
      setBusy(false);
    }
  }

  function load(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    void updateLinks("GET");
  }

  return (
    <section aria-label={`Guardian links for ${schoolName}`}>
      <h3>Guardian links for {schoolName}</h3>
      <form onSubmit={load}>
        <label>Student ID{" "}<input required value={studentId} disabled={busy} onChange={event => {
          setStudentId(event.target.value);
          setGuardians(undefined);
          setGuardianId("");
          setError("");
          setStatus("");
        }} /></label>{" "}
        <button disabled={busy}>Load guardians</button>
      </form>
      {busy && <p role="status">Updating guardian links…</p>}
      {error && <p role="alert">{error}</p>}
      {status && <p role="status">{status}</p>}
      {guardians && (
        <>
          {guardians.length === 0 ? <p>No guardians linked.</p> : (
            <ul>{guardians.map(({ userId }) => (
              <li key={userId}>
                {userId}{" "}
                <button type="button" disabled={busy} aria-label={`Unlink guardian ${userId}`}
                  onClick={() => {
                    if (window.confirm("Remove this guardian’s access to the student?")) {
                      void updateLinks("DELETE", userId);
                    }
                  }}>Unlink</button>
              </li>
            ))}</ul>
          )}
          <form onSubmit={event => {
            event.preventDefault();
            void updateLinks("PUT", guardianId);
          }}>
            <label>Guardian account ID{" "}<input required disabled={busy} value={guardianId}
              onChange={event => setGuardianId(event.target.value)} /></label>{" "}
            <button disabled={busy}>Link guardian</button>
          </form>
        </>
      )}
    </section>
  );
}
