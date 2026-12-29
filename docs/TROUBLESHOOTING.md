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

## SA-50

In Hands mode an app came to the front that is not on your list, for example because a link opened it. Saarthi touched nothing there and sent nothing of its screen to the model. Go back to the app you want and send "continue", or add the app under Settings, Hands. Wallet, password, authenticator, banking, UPI and payment apps, the App Store and Settings can never be added.

## SA-51

The iPhone locked during a Hands task. Unlock it and send "continue". A longer auto-lock time under Settings, Display & Brightness helps with long tasks.

## SA-52

A system question was on the screen, such as a request for location or notifications. Saarthi never answers these. Answer it yourself, then send "continue".

## SA-53

The second app, Saarthi Hands, is not running or does not answer. It must be started from your Mac after every restart of the iPhone: connect the iPhone and run `tools/start-hands.sh`. Then send "continue".

## SA-54

Saarthi is not paired with Saarthi Hands, or the key is no longer valid. Open Settings, Hands, tap Pair and allow the request on the iPhone.

## SA-55

A call or another app took the microphone. The open microphone is what keeps Saarthi running while it works in another app; its sound is thrown away. End the call or the recording and send "continue".
