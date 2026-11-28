"use client";

import { useEffect, useRef, useState, type FormEvent } from "react";
import type { SupabaseClient } from "@supabase/supabase-js";

type Notice = { id: string; title: string; body: string; published_at: string };
const pageSize = 20;

export function SchoolNotices({ client, schoolId, schoolName, canPublish }: {
  client: SupabaseClient;
  schoolId: string;
  schoolName: string;
  canPublish: boolean;
}) {
  const requestId = useRef<string | null>(null);
  const [notices, setNotices] = useState<Notice[]>();
  const [cursor, setCursor] = useState<Notice>();
  const [reload, setReload] = useState(0);
  const [loadError, setLoadError] = useState(false);
  const [publishing, setPublishing] = useState(false);
  const [feedback, setFeedback] = useState("");

  useEffect(() => {
    const controller = new AbortController();
    setLoadError(false);
    setNotices(undefined);

    async function load() {
      try {
        const { data, error } = await client.rpc("list_school_notices", {
          target_school_id: schoolId,
          before_published_at: cursor?.published_at ?? null,
          before_notice_id: cursor?.id ?? null,
        }).abortSignal(controller.signal);
        if (error) throw error;
        if (!controller.signal.aborted) setNotices(data ?? []);
      } catch {
        if (!controller.signal.aborted) setLoadError(true);
      }
    }
    void load();
    return () => controller.abort();
  }, [client, schoolId, cursor, reload]);

  async function publish(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    if (publishing) return;
    const form = event.currentTarget;
    const values = new FormData(form);
    const title = String(values.get("title")).trim();
    const body = String(values.get("body")).trim();
    if (!title || !body) {
      setFeedback("Enter a title and message.");
      return;
    }

    requestId.current ??= crypto.randomUUID();
    setPublishing(true);
    setFeedback("");
    try {
      const { error } = await client.rpc("publish_school_notice", {
        target_school_id: schoolId, notice_id: requestId.current, notice_title: title, notice_body: body,
      });
      if (error) throw error;
      requestId.current = null;
      form.reset();
      setFeedback("Notice published.");
      setCursor(undefined);
      setReload(value => value + 1);
    } catch {
      setFeedback("Could not confirm publication. Retry with the same title and message.");
    } finally {
      setPublishing(false);
    }
  }

  return (
    <section aria-label={`Notices for ${schoolName}`}>
      <h3>Notices for {schoolName}</h3>
      {canPublish && (
        <form onSubmit={publish} onChange={() => { requestId.current = null; setFeedback(""); }}>
          <fieldset disabled={publishing}>
            <legend>Publish a school-wide notice</legend>
            <p><label>Title <input name="title" required maxLength={120} /></label></p>
            <p><label>Message <textarea name="body" required maxLength={3000} rows={4} /></label></p>
            <button>{publishing ? "Publishing…" : "Publish notice"}</button>
          </fieldset>
        </form>
      )}
      {feedback && <p role="status">{feedback}</p>}
      {loadError ? <p role="alert">Could not load notices.{" "}
        <button type="button" onClick={() => setReload(value => value + 1)}>Retry</button></p>
        : !notices ? <p role="status">Loading notices…</p>
        : notices.length === 0 ? <p>No notices on this page.</p>
        : notices.slice(0, pageSize).map(notice => (
          <article key={notice.id}>
            <h4>{notice.title}</h4>
            <time dateTime={notice.published_at}>{new Date(notice.published_at).toLocaleString("en-IN", {
              timeZone: "Asia/Kolkata",
            })}</time>
            <p style={{ whiteSpace: "pre-wrap" }}>{notice.body}</p>
          </article>
        ))}
      {cursor && <button type="button" onClick={() => setCursor(undefined)}>Latest notices</button>}{" "}
      {notices && notices.length > pageSize && (
        <button type="button" onClick={() => setCursor(notices[pageSize - 1])}>Older notices</button>
      )}
    </section>
  );
}
