import { ajax } from "discourse/lib/ajax";
import { iconHTML } from "discourse/lib/icon-library";
import { cloneJSON, deepEqual } from "discourse/lib/object";
import { i18n } from "discourse-i18n";

const validatedFields = new WeakSet();

const initialValues = new WeakMap();

export function initializeFormTemplateAnswers(form, fields, values) {
  initialValues.delete(form);
  if (values) {
    initialValues.set(form, {
      saved: cloneJSON(values),
      edited: new Set(),
      displayed: collectFormTemplateAnswers(form, fields, false) ?? {},
    });
  }
}

export function markFormTemplateAnswerEdited(control) {
  initialValues.get(control.form)?.edited.add(control.name);
}

export function collectFormTemplateAnswers(
  form,
  fields,
  checkFormValidity = true
) {
  if (!form || !fields) {
    return null;
  }
  // The form has no fields while its template is loading or failed to load
  if (fields.length && !form.querySelector("[name]")) {
    return null;
  }
  if (checkFormValidity) {
    _validateFormTemplateData(form);
    if (!form.checkValidity()) {
      return null;
    }
  }

  const formData = new FormData(form);
  const answers = Object.create(null);

  for (const field of fields) {
    const values = formData.getAll(field.id);
    if (field.type === "checkbox") {
      answers[field.id] = values.length > 0;
    } else if (field.type === "tag-chooser" && field.attributes?.multiple) {
      const tags = values.filter((value) => value !== "");
      if (tags.length) {
        answers[field.id] = tags;
      }
    } else if (values.length > 0) {
      answers[field.id] = field.type === "multi-select" ? values : values[0];
    }
  }

  const initial = initialValues.get(form);
  if (initial) {
    for (const { id } of fields) {
      if (
        !initial.edited.has(String(id)) &&
        deepEqual(answers[id], initial.displayed[id])
      ) {
        if (Object.hasOwn(initial.saved, id)) {
          answers[id] = initial.saved[id];
        } else {
          delete answers[id];
        }
      }
    }
  }
  return answers;
}

export default async function renderFormTemplate(
  form,
  fields,
  id,
  categoryId,
  checkFormValidity = true,
  postId
) {
  const answers = collectFormTemplateAnswers(form, fields, checkFormValidity);
  if (!answers) {
    return null;
  }
  const payload = JSON.stringify({ id, answers });
  const { raw } = await ajax("/form-templates/render.json", {
    type: "POST",
    data: {
      category_id: categoryId,
      post_id: postId,
      form_template_data: payload,
    },
  });
  return { raw, payload };
}

function _errorId(field) {
  // Keep the escaped name a single token in the space-separated aria-describedby list.
  const escapedName = field.name.replace(
    /[^a-zA-Z0-9-]/gu,
    (character) => `_${character.codePointAt(0).toString(16)}_`
  );
  return field.id
    ? `${field.id}-error`
    : `form-template-field-error-${escapedName}`;
}

function _describedBy(field) {
  return (field.getAttribute("aria-describedby") || "")
    .split(/\s+/)
    .filter(Boolean);
}

function _clearError(field) {
  field
    .closest(".form-template-field")
    ?.querySelector(".form-template-field__error")
    ?.remove();
  field.setAttribute("aria-invalid", false);
  const errorId = _errorId(field);
  const remaining = _describedBy(field).filter((id) => id !== errorId);
  if (remaining.length) {
    field.setAttribute("aria-describedby", remaining.join(" "));
  } else {
    field.removeAttribute("aria-describedby");
  }
}

function _validateFormTemplateData(form) {
  const fields = Array.from(form.elements);

  fields.forEach((field) => {
    if (!field.closest(".form-template-field") || !field.name) {
      return;
    }

    if (field.validity.valid) {
      _clearError(field);
    }

    if (validatedFields.has(field)) {
      return;
    }

    validatedFields.add(field);

    field.addEventListener("invalid", () => {
      const container = field.closest(".form-template-field");
      if (!container || !field.name) {
        return;
      }

      let errorBox = container.querySelector(".form-template-field__error");
      if (!errorBox) {
        errorBox = document.createElement("p");
        errorBox.classList.add(
          "form-kit__errors",
          "form-template-field__error"
        );
        errorBox.setAttribute("aria-live", "assertive");
        container.append(errorBox);
      }

      const errorId = _errorId(field);
      errorBox.id = errorId;
      field.setAttribute("aria-invalid", true);
      field.setAttribute(
        "aria-describedby",
        [...new Set([..._describedBy(field), errorId])].join(" ")
      );

      const span = document.createElement("span");
      span.innerHTML = iconHTML("triangle-exclamation");
      const message = document.createTextNode("");
      _showErrorMessage(field, message);
      span.append(" ", message);
      errorBox.replaceChildren(span);
    });

    const validate = () => {
      if (field.checkValidity()) {
        _clearError(field);
      }
    };

    field.addEventListener("input", validate);
    field.addEventListener("change", validate);
    field.addEventListener("blur", validate);
  });
}

function _showErrorMessage(field, element) {
  if (field.validity.valueMissing) {
    const prefix = "form_templates.errors.value_missing";
    const types = ["select-one", "select-multiple", "checkbox"];

    const i18nMappings = {
      "select-one": "select_one",
      "select-multiple": "select_multiple",
    };

    _showErrorByType(element, field, prefix, types, i18nMappings);
  } else if (field.validity.typeMismatch) {
    const prefix = "form_templates.errors.type_mismatch";
    const types = [
      "color",
      "date",
      "email",
      "number",
      "password",
      "tel",
      "text",
      "url",
    ];
    _showErrorByType(element, field, prefix, types);
  } else if (field.validity.tooShort) {
    element.textContent = i18n("form_templates.errors.too_short", {
      count: field.minLength,
    });
  } else if (field.validity.tooLong) {
    element.textContent = i18n("form_templates.errors.too_long", {
      count: field.maxLength,
    });
  } else if (field.validity.rangeOverflow) {
    element.textContent = i18n("form_templates.errors.range_overflow", {
      count: field.max,
    });
  } else if (field.validity.rangeUnderflow) {
    element.textContent = i18n("form_templates.errors.range_underflow", {
      count: field.min,
    });
  } else if (field.validity.patternMismatch) {
    element.textContent = i18n("form_templates.errors.pattern_mismatch");
  } else if (field.validity.badInput) {
    element.textContent = i18n("form_templates.errors.bad_input");
  }
}

function _showErrorByType(element, field, prefix, types, i18nMappings) {
  if (!types.includes(field.type)) {
    element.textContent = i18n(`${prefix}.default`);
  } else {
    types.forEach((type) => {
      if (field.type === type) {
        element.textContent = i18n(
          `${prefix}.${
            i18nMappings && i18nMappings[type] ? i18nMappings[type] : type
          }`
        );
      }
    });
  }
}
