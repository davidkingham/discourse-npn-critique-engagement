export default function () {
  this.route("critique-leaderboard", {
    path: "/critique-engagement/leaderboard",
  });
  this.route("critique-hall-of-fame", {
    path: "/critique-engagement/hall-of-fame",
  });
  this.route("npn-editors-picks", { path: "/editors-picks" }, function () {
    this.route("show", { path: "/:year" });
  });
  this.route("critique-moderate", { path: "/moderate" });
  this.route("critique-editors-picks", { path: "/moderate/editors-picks" });
  this.route("critique-outreach", { path: "/moderate/outreach" });
  this.route("critique-report", { path: "/moderate/report" });
  this.route("critique-year-end", { path: "/moderate/year-end" });
  this.route("critique-year-end-overview", {
    path: "/moderate/year-end/overview",
  });
}
