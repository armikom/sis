// Removes the loading mark once Flutter has drawn its first frame.
window.addEventListener('flutter-first-frame', function () {
  var el = document.getElementById('boot');
  if (el) el.remove();
});
