function labelFor(choice, labels) {
  return labels?.get(choice) ?? choice;
}

export default <template>{{labelFor @choice @labels}}</template>
