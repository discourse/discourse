const dashboardFixtures = {
  "/admin/dashboard/sections/system.json": {
    id: "system",
    data: {
      version: {
        installed_version: "3.5.0.beta1",
        latest_version: "3.5.0.beta2",
        missing_versions_count: 1,
        updated_at: "2026-10-29T00:00:00.000Z",
      },
    },
  },
  "/admin/dashboard.json": {
    sections: [],
    configuration: { sections: [] },
    problems: [],
  },
};

export default dashboardFixtures;
