// Enter held down is one press. DButton acts on every repeat of the key, and
// the second one would take back the award that the first one gave.
// {{on "keydown" pressOnce capture=true}} comes before DButton's own listener.
export default function pressOnce(event) {
  if (event.repeat && event.key === "Enter") {
    event.preventDefault();
    event.stopImmediatePropagation();
  }
}
