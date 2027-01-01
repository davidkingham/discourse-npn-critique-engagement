import Component from "@glimmer/component";
import { tracked } from "@glimmer/tracking";
import { action } from "@ember/object";
import { LinkTo } from "@ember/routing";
import { service } from "@ember/service";
import Form from "discourse/components/form";
import { ajax } from "discourse/lib/ajax";
import { popupAjaxError } from "discourse/lib/ajax-error";
import { longDate } from "discourse/lib/formatter";
import { i18n } from "discourse-i18n";

const PREFIX = "npn_critique_engagement.year_end.gallery";

// The gallery page's own details for a year, and the switch that makes it
// public.
export default class NpnYearEndGalleryForm extends Component {
  @service dialog;

  // What the server returned for the last change made here.
  @tracked savedGallery;

  formData = {
    intro: this.args.gallery.intro ?? "",
    topic_url: this.args.gallery.topic_url ?? "",
    recognition_username: this.args.gallery.recognition_username ?? "",
    recognition_text: this.args.gallery.recognition_text ?? "",
  };

  #formApi;
  #publishing = false;

  get publishedAt() {
    return (this.savedGallery ?? this.args.gallery).published_at;
  }

  get status() {
    return this.publishedAt
      ? i18n(`${PREFIX}.published`, {
          date: longDate(new Date(this.publishedAt)),
        })
      : i18n(`${PREFIX}.unpublished`);
  }

  @action
  registerApi(api) {
    this.#formApi = api;
  }

  @action
  async save(data) {
    try {
      const result = await ajax("/moderate/year-end/gallery", {
        type: "PUT",
        data: {
          year: this.args.year,
          intro: data.intro ?? "",
          topic_url: data.topic_url ?? "",
          recognition_username: data.recognition_username ?? "",
          recognition_text: data.recognition_text ?? "",
          publish: this.#publishing,
        },
      });
      this.savedGallery = result;
    } catch (error) {
      popupAjaxError(error);
    }
  }

  @action
  publish() {
    this.dialog.yesNoConfirm({
      message: i18n(`${PREFIX}.publish_confirm`, { year: this.args.year }),
      didConfirm: async () => {
        this.#publishing = true;
        try {
          await this.#formApi.submit();
        } finally {
          this.#publishing = false;
        }
      },
    });
  }

  @action
  unpublish() {
    this.dialog.yesNoConfirm({
      message: i18n(`${PREFIX}.unpublish_confirm`, { year: this.args.year }),
      didConfirm: async () => {
        try {
          const result = await ajax("/moderate/year-end/gallery", {
            type: "DELETE",
            data: { year: this.args.year },
          });
          this.savedGallery = result;
        } catch (error) {
          popupAjaxError(error);
        }
      },
    });
  }

  <template>
    <section class="npn-year-end-gallery-form">
      <h2>{{i18n "npn_critique_engagement.year_end.gallery.title"}}</h2>
      <p class="npn-year-end-gallery-form__status">
        {{this.status}}
        <LinkTo @route="npn-editors-picks.show" @model={{@year}}>
          {{if
            this.publishedAt
            (i18n "npn_critique_engagement.year_end.gallery.view")
            (i18n "npn_critique_engagement.year_end.gallery.preview")
          }}
        </LinkTo>
      </p>

      <Form
        @data={{this.formData}}
        @onRegisterApi={{this.registerApi}}
        @onSubmit={{this.save}}
        as |form|
      >
        <form.Field
          @name="intro"
          @title={{i18n "npn_critique_engagement.year_end.gallery.intro"}}
          @description={{i18n
            "npn_critique_engagement.year_end.gallery.intro_description"
          }}
          @format="full"
          @type="textarea"
          @validation="length:0,5000"
          as |field|
        >
          <field.Control @height={{120}} />
        </form.Field>

        <form.Field
          @name="topic_url"
          @title={{i18n "npn_critique_engagement.year_end.gallery.topic"}}
          @description={{i18n
            "npn_critique_engagement.year_end.gallery.topic_description"
          }}
          @format="full"
          @type="input"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @name="recognition_username"
          @title={{i18n
            "npn_critique_engagement.year_end.gallery.recognition_username"
          }}
          @description={{i18n
            "npn_critique_engagement.year_end.gallery.recognition_username_description"
          }}
          @format="large"
          @type="input"
          as |field|
        >
          <field.Control />
        </form.Field>

        <form.Field
          @name="recognition_text"
          @title={{i18n
            "npn_critique_engagement.year_end.gallery.recognition_text"
          }}
          @description={{i18n
            "npn_critique_engagement.year_end.gallery.recognition_text_description"
          }}
          @format="full"
          @type="textarea"
          @validation="length:0,5000"
          as |field|
        >
          <field.Control @height={{120}} />
        </form.Field>

        <form.Actions>
          <form.Submit @label="npn_critique_engagement.year_end.gallery.save" />
          {{#if this.publishedAt}}
            <form.Button
              @action={{this.unpublish}}
              @label="npn_critique_engagement.year_end.gallery.unpublish"
              class="btn-danger"
            />
          {{else}}
            <form.Button
              @action={{this.publish}}
              @disabled={{if @placedCount false true}}
              @label="npn_critique_engagement.year_end.gallery.publish"
              class="btn-default npn-year-end-gallery-form__publish"
            />
          {{/if}}
        </form.Actions>
      </Form>
    </section>
  </template>
}
