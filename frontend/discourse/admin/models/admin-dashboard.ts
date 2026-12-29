import EmberObject from "@ember/object";
import { ajax } from "discourse/lib/ajax";

export interface AdminDashboardSection {
  id: string;
  data: unknown;
}

export interface AdminDashboardProblem {
  id: number;
  priority: "low" | "high";
  message: string;
  identifier: string;
}

/** Each loader populates a different subset. */
export interface AdminDashboardFields {
  sections?: { id: string }[];
  configuration?: { sections: { id: string; visible: boolean }[] };
  layout?: {
    highlights?: string[];
    reports?: { rows: number; cols: number }[];
  };
  problems?: AdminDashboardProblem[];
  loaded?: boolean;
}

// eslint-disable-next-line @typescript-eslint/no-empty-object-type, @typescript-eslint/no-unsafe-declaration-merging
export default interface AdminDashboard extends AdminDashboardFields {}

// eslint-disable-next-line @typescript-eslint/no-unsafe-declaration-merging
export default class AdminDashboard extends EmberObject {
  /** Fetch the section order and site advice without computing reports. */
  static async fetch(): Promise<AdminDashboard> {
    const json = await ajax<AdminDashboardFields>("/admin/dashboard.json");
    const model = AdminDashboard.create();

    model.setProperties({
      sections: json.sections,
      configuration: json.configuration,
      layout: json.layout,
      problems: json.problems,
    });

    return model;
  }

  /** Fetch one visible section for the requested date range. */
  static async fetchSection(
    id: string,
    { startDate, endDate }: { startDate: Date; endDate: Date }
  ): Promise<AdminDashboardSection> {
    return ajax<AdminDashboardSection>(
      `/admin/dashboard/sections/${encodeURIComponent(id)}.json`,
      {
        data: {
          start_date: moment(startDate).format("YYYY-MM-DD"),
          end_date: moment(endDate).format("YYYY-MM-DD"),
        },
      }
    );
  }

  static async fetchProblems(): Promise<AdminDashboard> {
    const json = await ajax<{ problems: AdminDashboardProblem[] }>(
      "/admin/dashboard/problems.json",
      {
        type: "POST",
      }
    );
    const model = AdminDashboard.create(json);

    model.set("loaded", true);

    return model;
  }
}

declare const moment: typeof import("moment");
