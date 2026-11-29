import seed from "./seed.json";

export const modes = ["Per Class", "Once Daily", "Twice Daily"] as const;
export const statuses = ["Present", "Absent", "Late"] as const;
export type Mode = typeof modes[number];
export type Status = typeof statuses[number];
export type Section = { id: string; name: string; mode: Mode };
export type Student = { id: string; name: string; sectionId: string; linked: boolean };
export type Mark = { studentId: string; date: string; slot: string; status: Status; corrections: { from: Status; reason: string }[] };
export type Payment = { receipt: number; amount: number; method: string; reversal?: string };
export type Invoice = { id: string; studentId: string; description: string; amount: number; payments: Payment[] };
export type DemoState = {
  sections: Section[];
  students: Student[];
  attendance: Mark[];
  invoices: Invoice[];
  notices: { id: string; title: string; body: string }[];
};

export type DemoAction =
  | { kind: "section"; name: string; mode: Mode; sectionId?: string }
  | { kind: "import"; csv: string; sectionId: string }
  | { kind: "link"; studentId: string }
  | { kind: "notice"; title: string; body: string }
  | { kind: "mark"; studentId: string; date: string; slot: string; status: Status; reason: string }
  | { kind: "invoice"; studentId: string; description: string; amount: number }
  | { kind: "payment"; invoiceId: string; amount: number; method: string }
  | { kind: "reverse"; invoiceId: string; receipt: number; reason: string };

export const balance = (invoice: Invoice) =>
  invoice.amount - invoice.payments.reduce((sum, payment) => sum + (payment.reversal ? 0 : payment.amount), 0);
export const money = (paise: number) =>
  new Intl.NumberFormat("en-IN", { style: "currency", currency: "INR" }).format(paise / 100);

export function previewRoster(csv: string, existing: Student[], sectionId: string): Student[] {
  const lines = csv.trim().split(/\r?\n/);
  if (lines.shift()?.trim() !== "admission_number,display_name" || !lines.length) {
    throw new Error("Use the admission_number,display_name header and at least one student.");
  }
  const ids = new Set(existing.map(student => student.id));
  return lines.map((line, index) => {
    const fields = line.split(",").map(field => field.trim());
    const [id, name] = fields;
    if (fields.length !== 2 || !id || !name) throw new Error(`Row ${index + 2}: enter an admission number and name.`);
    if (ids.has(id)) throw new Error(`Row ${index + 2}: admission number ${id} already exists.`);
    ids.add(id);
    return { id, name, sectionId, linked: false };
  });
}

function apply(state: DemoState, action: DemoAction): DemoState {
  const next = structuredClone(state);
  switch (action.kind) {
    case "section": {
      const name = action.name.trim();
      if (!name) throw new Error("Enter a section name.");
      const section = next.sections.find(item => item.id === action.sectionId);
      if (section) {
        const hasMarks = next.attendance.some(mark => next.students.some(student => student.id === mark.studentId && student.sectionId === section.id));
        if (hasMarks && section.mode !== action.mode) throw new Error("Attendance type is locked after marks are recorded.");
        Object.assign(section, { name, mode: action.mode });
      } else {
        next.sections.push({ id: crypto.randomUUID(), name, mode: action.mode });
      }
      break;
    }
    case "import":
      if (!next.sections.some(section => section.id === action.sectionId)) throw new Error("Choose a section.");
      next.students.push(...previewRoster(action.csv, next.students, action.sectionId));
      break;
    case "link": {
      const student = next.students.find(item => item.id === action.studentId);
      if (!student) throw new Error("Choose a student.");
      student.linked = !student.linked;
      break;
    }
    case "notice":
      if (!action.title.trim() || !action.body.trim()) throw new Error("Enter a title and message.");
      next.notices.unshift({ id: crypto.randomUUID(), title: action.title.trim(), body: action.body.trim() });
      break;
    case "mark": {
      const student = next.students.find(item => item.id === action.studentId);
      const section = next.sections.find(item => item.id === student?.sectionId);
      if (!section || !action.date || !attendanceSlots(section.mode).includes(action.slot)) throw new Error("Choose a valid date and slot.");
      const current = next.attendance.find(mark => mark.studentId === action.studentId && mark.date === action.date && mark.slot === action.slot);
      if (!current) next.attendance.push({ studentId: action.studentId, date: action.date, slot: action.slot, status: action.status, corrections: [] });
      else if (current.status !== action.status) {
        if (!action.reason.trim()) throw new Error("Enter a reason for the correction.");
        current.corrections.push({ from: current.status, reason: action.reason.trim() });
        current.status = action.status;
      }
      break;
    }
    case "invoice":
      if (!next.students.some(student => student.id === action.studentId) || !action.description.trim()
        || !Number.isSafeInteger(action.amount) || action.amount <= 0) throw new Error("Enter a student, description, and positive amount.");
      next.invoices.unshift({ id: crypto.randomUUID(), studentId: action.studentId, description: action.description.trim(), amount: action.amount, payments: [] });
      break;
    case "payment": {
      const invoice = next.invoices.find(item => item.id === action.invoiceId);
      if (!invoice || !Number.isSafeInteger(action.amount) || action.amount <= 0 || action.amount > balance(invoice)) {
        throw new Error("Payment must be positive and within the outstanding balance.");
      }
      const receipt = 1 + Math.max(0, ...next.invoices.flatMap(item => item.payments.map(payment => payment.receipt)));
      invoice.payments.push({ receipt, amount: action.amount, method: action.method });
      break;
    }
    case "reverse": {
      const payment = next.invoices.find(item => item.id === action.invoiceId)?.payments.find(item => item.receipt === action.receipt);
      if (!payment || payment.reversal || !action.reason.trim()) throw new Error("Choose an active receipt and enter a reversal reason.");
      payment.reversal = action.reason.trim();
      break;
    }
  }
  return next;
}

export function attendanceSlots(mode: Mode) {
  if (mode === "Once Daily") return ["Daily"];
  if (mode === "Twice Daily") return ["Session 1", "Session 2"];
  return ["Period 1", "Period 2", "Period 3", "Period 4", "Period 5", "Period 6"];
}

export interface DemoRepository {
  load(): Promise<DemoState>;
  execute(action: DemoAction): Promise<DemoState>;
  reset(): Promise<DemoState>;
}

const storageKey = "ednexus-phase-one-demo-v1";
const initial = () => structuredClone(seed) as DemoState;

export const demoRepository: DemoRepository = {
  async load() {
    const saved = localStorage.getItem(storageKey);
    return saved ? JSON.parse(saved) as DemoState : initial();
  },
  async execute(action) {
    const next = apply(await this.load(), action);
    localStorage.setItem(storageKey, JSON.stringify(next));
    return next;
  },
  async reset() {
    localStorage.removeItem(storageKey);
    return initial();
  },
};
