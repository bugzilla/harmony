/* This Source Code Form is subject to the terms of the Mozilla Public
 * License, v. 2.0. If a copy of the MPL was not distributed with this file,
 * You can obtain one at http://mozilla.org/MPL/2.0/.
 *
 * This Source Code Form is "Incompatible With Secondary Licenses", as
 * defined by the Mozilla Public License, v. 2.0.
 */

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
