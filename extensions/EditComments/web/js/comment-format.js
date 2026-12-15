/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this file,
 * You can obtain one at http://mozilla.org/MPL/2.0/.
 *
 * This Source Code Form is "Incompatible With Secondary Licenses", as
 * defined by the Mozilla Public License, v. 2.0.
 */

document.addEventListener('change', event => {
  const box = event.target;
  if (!box.matches('.edit-comment-format')) return;
  const field = box.form.elements.namedItem('edit_comment_format_' + box.dataset.commentId);
  field.disabled = box.checked === box.defaultChecked;
  field.value = box.checked ? '1' : '0';
});
