import Form from "discourse/components/form";

export default <template>
  <Form as |form|>
    <form.Alert @icon="circle-info">
      You can edit this form.
    </form.Alert>
    <form.Alert @icon="triangle-exclamation" @type="warning">
      Changing the address breaks existing links.
    </form.Alert>
    <form.Alert @icon="xmark" @type="error">
      The connection failed. Check the API key.
    </form.Alert>
    <form.Alert @icon="check" @type="success">
      The connection works.
    </form.Alert>
  </Form>
</template>
