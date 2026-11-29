import NpnReworkPrompt from "discourse/plugins/discourse-npn-critique-engagement/discourse/components/npn-rework-prompt";

// Above the posts of a critique topic. The prompt itself only renders for
// the photographer on a reworked topic.
export default <template>
  <NpnReworkPrompt @topic={{@outletArgs.model}} />
</template>
