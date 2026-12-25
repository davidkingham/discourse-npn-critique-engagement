// For pretender: what the browser reports when the connection drops before an
// answer. There is no status at all.
export default function loseConnection(request) {
  setTimeout(() => request.onerror(new Event("error")));
  return new Promise(() => {});
}
