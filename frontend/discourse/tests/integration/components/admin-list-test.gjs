import { render } from "@ember/test-helpers";
import { module, test } from "qunit";
import AdminList from "discourse/admin/components/admin-list";
import { setPrefix } from "discourse/lib/get-url";
import { setupRenderingTest } from "discourse/tests/helpers/component-test";

module("Integration | Component | AdminList", function (hooks) {
  setupRenderingTest(hooks);

  test("renders a row of cells per item", async function (assert) {
    setPrefix("/forum");
    const items = [
      { name: "staff", about: "Staff members", count: 3 },
      { name: "mods", count: 1 },
    ];

    await render(
      <template>
        <AdminList @itemKey="name" @items={{items}} @rowClass="my-row">
          <:head as |Header|>
            <Header>Name</Header>
            <Header>Count</Header>
          </:head>
          <:row as |item cell|>
            <cell.Overview
              @about={{item.about}}
              @model={{item.name}}
              @name={{item.name}}
              @route="group.members"
            >
              <:badges>
                <cell.Badge @href="/filter">Linked</cell.Badge>
                <cell.Badge>Plain</cell.Badge>
              </:badges>
            </cell.Overview>
            <cell.Detail @label="Count">{{item.count}}</cell.Detail>
            <cell.Controls><button type="button">Edit</button></cell.Controls>
          </:row>
        </AdminList>
      </template>
    );

    assert.dom(".admin-list .d-table__header-cell").exists({ count: 2 });
    assert.dom(".admin-list__row.my-row").exists({ count: 2 });

    const staff = ".admin-list__row[data-item-id='staff']";
    assert
      .dom(`${staff} .admin-list__link`)
      .hasAttribute("href", "/g/staff/members");
    assert.dom(`${staff} .admin-list__name`).hasText("staff");
    assert.dom(`${staff} .admin-list__about`).hasText("Staff members");
    assert
      .dom(".admin-list__row[data-item-id='mods'] .admin-list__about")
      .doesNotExist();

    assert
      .dom(`${staff} a.admin-list__badge`)
      .hasAttribute("href", "/forum/filter");
    assert.dom(`${staff} span.admin-list__badge`).hasText("Plain");
    assert.dom(`${staff} .--detail .d-table__mobile-label`).hasText("Count");
    assert.dom(`${staff} .--detail`).hasText(/3/);
    assert.dom(`${staff} .--controls button`).hasText("Edit");
  });

  test("renders nothing without items", async function (assert) {
    await render(
      <template>
        <AdminList @items={{array}}>
          <:head as |Header|><Header>Name</Header></:head>
        </AdminList>
      </template>
    );

    assert.dom(".admin-list").doesNotExist();
  });
});
