import { module, test } from "qunit";
import sinon from "sinon";
import UsernameValidationHelper from "discourse/lib/username-validation-helper";
import User from "discourse/models/user";

function buildHelper(assert, getAccountUsername) {
  return new UsernameValidationHelper({
    getAccountUsername,
    getAccountEmail: () => "user@example.com",
    getPrefilledUsername: () => null,
    siteSettings: { min_username_length: 3, max_username_length: 20 },
    isInvalid: () => false,
    updateIsDeveloper: (isDeveloper) => assert.step(String(isDeveloper)),
  });
}

module("Unit | Lib | username-validation-helper", function () {
  test("an older availability response cannot replace the current username result", async function (assert) {
    let username = "first-name";
    const olderResponse = Promise.withResolvers();
    const checkUsername = sinon.stub(User, "checkUsername");
    checkUsername.withArgs("first-name").returns(olderResponse.promise);
    checkUsername.withArgs("second-name").resolves({ available: true });

    const helper = buildHelper(assert, () => username);

    const olderCheck = helper.checkUsernameAvailability();
    username = "second-name";
    await helper.checkUsernameAvailability();
    olderResponse.resolve({ available: false, is_developer: true });
    await olderCheck;

    assert.true(helper.usernameValidation.ok, "the new username is available");
    assert.verifySteps(["false"], "only the current response updates signup");
  });

  test("an older response for the same username cannot replace the newer result", async function (assert) {
    const olderResponse = Promise.withResolvers();
    sinon
      .stub(User, "checkUsername")
      .onFirstCall()
      .returns(olderResponse.promise)
      .onSecondCall()
      .resolves({ available: true });

    const helper = buildHelper(assert, () => "same-name");

    const olderCheck = helper.checkUsernameAvailability();
    await helper.checkUsernameAvailability();
    olderResponse.resolve({ available: false, is_developer: true });
    await olderCheck;

    assert.true(helper.usernameValidation.ok, "the newest check wins");
    assert.verifySteps(["false"], "the superseded response is ignored");
  });
});
