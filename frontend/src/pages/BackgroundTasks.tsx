import { useEffect, useState } from "react";
import { DataTable } from "../components/DataTable";
import { PageHeader, RelTime, StatusPill, type Tone } from "../components/ui";
import { apiFetch } from "../lib/apiClient";
import { ErrorBox, Loading } from "./pageBits";

interface BackgroundTask {
  id: string;
  class: string;
  displayType: string;
  namespace: string;
  pid: string;
  runningState: string;
  progressCurrent: number;
  progressTotal: number;
  progressUnits: string;
  progressDetails: string;
  startTime: string;
  hasEnded: number;
}

const stateTone = (s: string): Tone =>
  /run/i.test(s)
    ? "success"
    : /error|fail|abort/i.test(s)
      ? "danger"
      : "neutral";

/// System Operations → Background Tasks: a live view of background jobs. Compact/Defragment (started from
/// the Databases page) show up here while they run.
export function BackgroundTasksPage() {
  const [rows, setRows] = useState<BackgroundTask[] | null>(null);
  const [error, setError] = useState<string | null>(null);
  const load = () => {
    apiFetch<BackgroundTask[]>("/background-tasks")
      .then(setRows)
      .catch((err: Error) => setError(err.message));
  };
  useEffect(load, []);

  return (
    <>
      <PageHeader
        breadcrumb="Monitoring / Background Tasks"
        title="Background Tasks"
        description="Live view of background jobs, such as a database compact or defragment started from Databases."
        actions={
          <button className="btn" onClick={load}>
            Refresh
          </button>
        }
      />

      <ErrorBox text={error} />
      {!rows && !error && <Loading />}
      {rows && (
        <DataTable
          columns={[
            { key: "displayType", label: "Task" },
            { key: "namespace", label: "Namespace", mono: true },
            { key: "pid", label: "PID", mono: true },
            {
              key: "runningState",
              label: "State",
              render: (r) => (
                <StatusPill tone={stateTone(r.runningState)}>
                  {r.runningState || "—"}
                </StatusPill>
              ),
            },
            { key: "progressCurrent", label: "Progress", mono: true },
            { key: "progressUnits", label: "Units" },
            {
              key: "startTime",
              label: "Started",
              render: (r) => <RelTime value={r.startTime} />,
            },
          ]}
          rows={rows}
          rowKey={(r) => r.id}
        />
      )}
    </>
  );
}
