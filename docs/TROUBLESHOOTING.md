# Troubleshooting

Every failure in Saarthi has a code. Find it here. After most failures you can send "continue": finished steps, the task list and the notes are kept.

## SA-10

The API key was rejected. It may be mistyped, deleted or from another account. Open Settings, paste a valid key from the Claude Console and send your message again.

## SA-20

The connection to the API failed, and trying again did not help. Check Wi-Fi or mobile data, and any VPN or content filter. Then send "continue".

## SA-21

The model has no capacity right now, or your rate limit is reached, and the fallback model could not answer either. Wait a minute and send "continue". If it happens often, choose another model in Settings or raise the limit in the Claude Console.

## SA-22

The API refused the request. The message says why, for example when the account has no credit left. Send "continue" once. If it fails again, start a new chat.

## SA-30

The conversation no longer fits, even after older page contents were removed. Start a new chat and ask for a smaller part of the task.

## SA-31

The saved conversation no longer matches the model's earlier reasoning, and leaving that reasoning out did not help. Start a new chat.

## SA-32

The answer was longer than one reply allows, three times in a row. Ask for a shorter answer or for one part at a time.

## SA-33

The model declined the request. Say what you want in other words. If the page itself is the reason, start a new chat on another page.

## SA-40

The same action gave the same result six times in a row, so Saarthi stopped. Look at the page: it may need a login, a CAPTCHA or a choice that only you can make. Do that, then say how to go on.

## SA-41

The task reached the step limit set for this run. Send "continue" to go on.

## SA-49

Something failed that Saarthi has no better name for. Send "continue" once. If it fails again, close the app and open it again.
