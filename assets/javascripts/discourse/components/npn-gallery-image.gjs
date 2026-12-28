import Component from "@glimmer/component";

const Photograph = <template>
  <img
    src={{@image.src}}
    srcset={{@image.srcset}}
    sizes={{if @image.srcset @sizes}}
    alt={{@alt}}
    width={{@image.width}}
    height={{@image.height}}
    loading={{if @eager "eager" "lazy"}}
  />
</template>;

// A whole photograph, never enlarged past its own size and linked to its
// critique when the viewer can open it.
export default class NpnGalleryImage extends Component {
  get sizes() {
    const { image, maxWidth } = this.args;
    const width = Math.min(maxWidth, image.width ?? maxWidth);
    return `(max-width: ${width}px) 100vw, ${width}px`;
  }

  <template>
    {{#if @url}}
      <a href={{@url}} class="npn-gallery-image">
        <Photograph
          @alt={{@alt}}
          @eager={{@eager}}
          @image={{@image}}
          @sizes={{this.sizes}}
        />
      </a>
    {{else}}
      <div class="npn-gallery-image">
        <Photograph
          @alt={{@alt}}
          @eager={{@eager}}
          @image={{@image}}
          @sizes={{this.sizes}}
        />
      </div>
    {{/if}}
  </template>
}
