/* Only submit comments edited by this user on this page. */
document.addEventListener('input', event => {
  const field = event.target;
  if (!field.matches('.classic-comment-editor textarea')) return;
  if (field.value === field.defaultValue) {
    field.removeAttribute('name');
  } else {
    field.name = field.dataset.fieldName;
  }
});
