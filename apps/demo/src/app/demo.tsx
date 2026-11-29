"use client";

import { useEffect, useState, type FormEvent, type ReactNode } from "react";
import {
  attendanceSlots, balance, demoRepository, modes, money, previewRoster, statuses,
  type DemoAction, type DemoState, type Invoice, type Mode, type Status,
} from "../demo/data";

const roles = ["School admin", "Teacher", "Accountant", "Guardian", "Principal"] as const;
type Role = typeof roles[number];
type ViewProps = { data: DemoState; save: (action: DemoAction) => Promise<boolean> };

function Panel({ title, children }: { title: string; children: ReactNode }) {
  return <section className="panel"><h2>{title}</h2>{children}</section>;
}

function field(data: FormData, name: string) {
  return String(data.get(name) ?? "");
}

function amountInPaise(value: string) {
  if (!/^\d{1,10}(?:\.\d{1,2})?$/.test(value)) return 0;
  const [whole, decimal = ""] = value.split(".");
  return Number(whole) * 100 + Number(decimal.padEnd(2, "0"));
}

function submit(action: (data: FormData) => Promise<boolean>, reset = true) {
  return async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    const form = event.currentTarget;
    if (await action(new FormData(form)) && reset) form.reset();
  };
}

export function Demo() {
  const [role, setRole] = useState<Role>("School admin");
  const [data, setData] = useState<DemoState>();
  const [feedback, setFeedback] = useState<{ text: string; error?: boolean }>();

  useEffect(() => {
    void demoRepository.load().then(setData).catch(() => {
      setFeedback({ text: "Saved demo data could not be read. Reset the demo to start again.", error: true });
    });
  }, []);

  async function save(action: DemoAction) {
    try {
      setData(await demoRepository.execute(action));
      setFeedback({ text: "Changes saved." });
      return true;
    } catch (error) {
      setFeedback({ text: error instanceof Error ? error.message : "Could not save changes.", error: true });
      return false;
    }
  }

  async function reset() {
    if (!window.confirm("Restore the original sample records and clear your demo changes?")) return;
    try {
      setData(await demoRepository.reset());
      setRole("School admin");
      setFeedback({ text: "Demo reset." });
    } catch {
      setFeedback({ text: "Browser storage could not be reset.", error: true });
    }
  }

  return (
    <div className="workspace">
      <aside>
        <div className="brand"><span aria-hidden="true">E</span><div>EdNexus<small>Phase 1 demo</small></div></div>
        <nav aria-label="Demo roles">
          {roles.map(item => <button key={item} aria-current={role === item ? "page" : undefined} onClick={() => {
            setRole(item);
            setFeedback(undefined);
          }}>{item}</button>)}
        </nav>
        <button className="reset" onClick={() => void reset()}>Reset demo</button>
      </aside>
      <main>
        <header><p>Demo School A</p><h1>{role}</h1></header>
        {feedback && <p className={feedback.error ? "error" : "feedback"} role={feedback.error ? "alert" : "status"}>{feedback.text}</p>}
        {data ? (
          <div className="panels" key={role}>
            {role === "School admin" && <Admin data={data} save={save} />}
            {role === "Teacher" && <Teacher data={data} save={save} />}
            {role === "Accountant" && <Accountant data={data} save={save} />}
            {role === "Guardian" && <Guardian data={data} />}
            {role === "Principal" && <Principal data={data} />}
          </div>
        ) : !feedback && <p role="status">Loading demo records…</p>}
      </main>
    </div>
  );
}

const sample = "admission_number,display_name\nDEMO-003,Meera Shah";
function Admin({ data, save }: ViewProps) {
  const [sectionId, setSectionId] = useState(data.sections[0]?.id ?? "");
  const [csv, setCsv] = useState(sample);
  const [preview, setPreview] = useState<string[]>();
  const [previewError, setPreviewError] = useState("");

  function checkRoster() {
    try {
      setPreview(previewRoster(csv, data.students, sectionId).map(student => `${student.id} · ${student.name}`));
      setPreviewError("");
    } catch (error) {
      setPreview(undefined);
      setPreviewError(error instanceof Error ? error.message : "Invalid roster.");
    }
  }

  return <>
    <Panel title="Classes and attendance settings">
      <div className="rows">{data.sections.map(section => (
        <form key={section.id} className="inline-form" onSubmit={submit(values => save({
          kind: "section", sectionId: section.id, name: field(values, "name"), mode: field(values, "mode") as Mode,
        }), false)}>
          <label>Section name<input name="name" defaultValue={section.name} required /></label>
          <label>Attendance type<select name="mode" defaultValue={section.mode}>{modes.map(mode => <option key={mode}>{mode}</option>)}</select></label>
          <button>Save settings</button>
        </form>
      ))}</div>
      <form className="inline-form" onSubmit={submit(values => save({
        kind: "section", name: field(values, "name"), mode: field(values, "mode") as Mode,
      }))}>
        <label>New section<input name="name" placeholder="Grade 6 · Section A" required /></label>
        <label>Attendance type<select name="mode" defaultValue="Once Daily">{modes.map(mode => <option key={mode}>{mode}</option>)}</select></label>
        <button>Add section</button>
      </form>
    </Panel>
    <Panel title="Import student roster">
      <label>Section<select value={sectionId} onChange={event => { setSectionId(event.target.value); setPreview(undefined); }}>
        {data.sections.map(section => <option key={section.id} value={section.id}>{section.name}</option>)}
      </select></label>
      <label>Roster CSV<textarea rows={4} value={csv} onChange={event => { setCsv(event.target.value); setPreview(undefined); setPreviewError(""); }} /></label>
      <div className="actions"><button type="button" className="secondary" onClick={checkRoster}>Preview roster</button>
        <button type="button" disabled={!preview} onClick={async () => {
          if (await save({ kind: "import", csv, sectionId })) setPreview(undefined);
        }}>Import students</button></div>
      {previewError && <p className="error" role="alert">{previewError}</p>}
      {preview && <ul>{preview.map(row => <li key={row}>{row}</li>)}</ul>}
    </Panel>
    <Panel title="Guardian links">
      <ul className="items">{data.students.map(student => (
        <li key={student.id}><span><strong>{student.name}</strong><small>{student.id} · {student.linked ? "Linked" : "Unlinked"}</small></span>
          <button className="secondary" onClick={() => void save({ kind: "link", studentId: student.id })}>
            {student.linked ? "Unlink guardian" : "Link demo guardian"}
          </button></li>
      ))}</ul>
    </Panel>
    <Panel title="Publish a school notice">
      <form onSubmit={submit(values => save({ kind: "notice", title: field(values, "title"), body: field(values, "body") }))}>
        <label>Title<input name="title" required maxLength={120} /></label>
        <label>Message<textarea name="body" required maxLength={3000} rows={3} /></label>
        <button>Publish notice</button>
      </form>
      <Notices data={data} />
    </Panel>
  </>;
}

function today() {
  return new Intl.DateTimeFormat("sv-SE", { timeZone: "Asia/Kolkata" }).format(new Date());
}

function Teacher({ data, save }: ViewProps) {
  const [sectionId, setSection] = useState(data.sections[0]?.id ?? "");
  const [date, setDate] = useState(today);
  const [slotIndex, setSlotIndex] = useState(0);
  const section = data.sections.find(item => item.id === sectionId);
  const slots = attendanceSlots(section?.mode ?? "Once Daily");
  const slot = slots[slotIndex] ?? slots[0];
  const students = data.students.filter(student => student.sectionId === sectionId);

  return <Panel title="Attendance register">
    <div className="inline-form filters">
      <label>Section<select value={sectionId} onChange={event => { setSection(event.target.value); setSlotIndex(0); }}>
        {data.sections.map(item => <option key={item.id} value={item.id}>{item.name}</option>)}
      </select></label>
      <label>Date<input type="date" value={date} max={today()} required onChange={event => setDate(event.target.value)} /></label>
      <label>Attendance slot<select value={slotIndex} onChange={event => setSlotIndex(Number(event.target.value))}>
        {slots.map((item, index) => <option key={item} value={index}>{item}</option>)}
      </select></label>
    </div>
    {!students.length && <p>No students in this section.</p>}
    {students.map(student => {
      const mark = data.attendance.find(item => item.studentId === student.id && item.date === date && item.slot === slot);
      return <form className="inline-form register-row" key={`${student.id}:${date}:${slot}:${mark?.corrections.length ?? 0}:${mark?.status ?? ""}`}
        onSubmit={submit(values => save({ kind: "mark", studentId: student.id, date, slot,
          status: field(values, "status") as Status, reason: field(values, "reason") }), false)}>
        <span><strong>{student.name}</strong><small>{student.id} · {mark?.status ?? "Unmarked"}</small>
          {mark?.corrections.map(({ from, reason }, index) => <small key={index}>Corrected from {from} · {reason}</small>)}</span>
        <label>Status<select name="status" defaultValue={mark?.status ?? ""} required>
          <option value="" disabled>Choose status</option>{statuses.map(status => <option key={status}>{status}</option>)}
        </select></label>
        {mark && <label>Correction reason<input name="reason" /></label>}
        <button disabled={!date}>{mark ? "Save correction" : "Save mark"}</button>
      </form>;
    })}
  </Panel>;
}

function Accountant({ data, save }: ViewProps) {
  return <>
    <Panel title="Create an invoice">
      <form className="inline-form" onSubmit={submit(values => save({ kind: "invoice", studentId: field(values, "student"),
        description: field(values, "description"), amount: amountInPaise(field(values, "amount")) }))}>
        <label>Student<select name="student" required>{data.students.map(student => <option key={student.id} value={student.id}>{student.name} · {student.id}</option>)}</select></label>
        <label>Description<input name="description" placeholder="Term fees" required /></label>
        <label>Amount (INR)<input name="amount" inputMode="decimal" placeholder="500" required /></label>
        <button>Create invoice</button>
      </form>
    </Panel>
    <Panel title="Fee ledger">
      {data.invoices.length === 0 && <p>No invoices yet.</p>}
      {data.invoices.map(invoice => (
        <article className="record" key={invoice.id}>
          <InvoiceSummary invoice={invoice} />
          <p>{data.students.find(student => student.id === invoice.studentId)?.name}</p>
          {balance(invoice) > 0 && <form className="inline-form" onSubmit={submit(values => save({ kind: "payment", invoiceId: invoice.id,
            amount: amountInPaise(field(values, "amount")), method: field(values, "method") }))}>
            <label>Payment (INR)<input name="amount" inputMode="decimal" placeholder="200" required /></label>
            <label>Method<select name="method"><option>Cash</option><option>Bank transfer</option><option>UPI</option></select></label>
            <button>Record payment</button>
          </form>}
          <ul className="items">{invoice.payments.map(payment => (
            <li key={payment.receipt}><span><strong>Receipt #{payment.receipt} · {money(payment.amount)}</strong>
              <small>{payment.method}{payment.reversal && ` · Reversed: ${payment.reversal}`}</small></span>
              {!payment.reversal && <form className="inline-form" onSubmit={submit(values => save({ kind: "reverse",
                invoiceId: invoice.id, receipt: payment.receipt, reason: field(values, "reason") }))}>
                <label>Reversal reason<input name="reason" required /></label>
                <button className="secondary">Reverse payment</button>
              </form>}</li>
          ))}</ul>
        </article>
      ))}
    </Panel>
  </>;
}

function InvoiceSummary({ invoice }: { invoice: Invoice }) {
  return <div className="summary"><strong>{invoice.description}</strong><span>{money(invoice.amount)} invoiced · {money(balance(invoice))} outstanding</span></div>;
}

function Guardian({ data }: { data: DemoState }) {
  const children = data.students.filter(student => student.linked);
  const [selectedId, select] = useState(children[0]?.id ?? "");
  const child = children.find(student => student.id === selectedId);
  const marks = data.attendance.filter(mark => mark.studentId === child?.id);
  const invoices = data.invoices.filter(invoice => invoice.studentId === child?.id);
  return <>
    <Panel title="Your children">
      {children.length ? <label>Child<select value={selectedId} onChange={event => select(event.target.value)}>
        {children.map(student => <option key={student.id} value={student.id}>{student.name} · {student.id}</option>)}
      </select></label> : <p>No linked children.</p>}
    </Panel>
    {child && <>
      <Panel title="Attendance">
        {marks.length ? <ul>{marks.map(mark => <li key={`${mark.date}:${mark.slot}`}>{mark.date} · {mark.slot} · {mark.status}</li>)}</ul> : <p>No attendance marks yet.</p>}
      </Panel>
      <Panel title="Fees and receipts">
        {invoices.length ? invoices.map(invoice => <article className="record" key={invoice.id}>
          <InvoiceSummary invoice={invoice} />
          {invoice.payments.length > 0 && <ul>{invoice.payments.map(payment => <li key={payment.receipt}>
            Receipt #{payment.receipt} · {money(payment.amount)} · {payment.method}{payment.reversal && " · Reversed"}
          </li>)}</ul>}
        </article>) : <p>No invoices yet.</p>}
      </Panel>
    </>}
    <Panel title="School notices"><Notices data={data} /></Panel>
  </>;
}

function Principal({ data }: { data: DemoState }) {
  const [date, setDate] = useState(today);
  const marks = data.attendance.filter(mark => mark.date === date);
  const invoiced = data.invoices.reduce((sum, invoice) => sum + invoice.amount, 0);
  const outstanding = data.invoices.reduce((sum, invoice) => sum + balance(invoice), 0);
  return <>
    <Panel title="Attendance totals">
      <label>Attendance date<input type="date" value={date} onChange={event => setDate(event.target.value)} /></label>
      <dl className="metrics">{statuses.map(status => <div key={status}><dt>{status}</dt><dd>{marks.filter(mark => mark.status === status).length}</dd></div>)}</dl>
    </Panel>
    <Panel title="Fee totals">
      <dl className="metrics">{[["Invoiced", invoiced], ["Collected", invoiced - outstanding], ["Outstanding", outstanding]].map(([label, total]) => (
        <div key={label}><dt>{label}</dt><dd>{money(Number(total))}</dd></div>
      ))}</dl>
    </Panel>
    <Panel title="School notices"><Notices data={data} /></Panel>
  </>;
}

function Notices({ data }: { data: DemoState }) {
  return data.notices.length ? data.notices.map(notice => (
    <article className="record" key={notice.id}><strong>{notice.title}</strong><p className="notice">{notice.body}</p></article>
  )) : <p>No notices published.</p>;
}
