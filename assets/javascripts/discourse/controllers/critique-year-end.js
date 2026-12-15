import Controller from "@ember/controller";

export default class CritiqueYearEndController extends Controller {
  queryParams = ["year", "category"];
  year = null;
  category = null;
}
