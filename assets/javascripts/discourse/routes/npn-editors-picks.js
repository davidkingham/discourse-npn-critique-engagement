import DiscourseRoute from "discourse/routes/discourse";

// Without its own file the parent route resolves to npn-editors-picks/index,
// which loads the overview on every year's page and doubles the page title.
export default class NpnEditorsPicksRoute extends DiscourseRoute {}
