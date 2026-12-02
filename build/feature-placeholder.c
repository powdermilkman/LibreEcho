/*
 * Placeholder daemon for a fixed firmware add-on slot whose feature this fork
 * removed.  The updater and installer still require all five slots (airplay2,
 * tts, wakeword, stt, assistant), so the stt and assistant payloads keep their
 * daemon path but carry this program instead of the old on-device speech
 * recogniser and assistant.  Home Assistant does both jobs now.
 *
 * It does nothing and exits successfully, so an init script or a health check
 * that starts it sees a clean stop rather than a crash loop.
 */
#include <stdio.h>

int main(int argc, char **argv)
{
    (void)argc;
    fprintf(stderr, "%s: this add-on slot is empty in this firmware; "
                    "Home Assistant provides the feature\n",
            argv && argv[0] ? argv[0] : "libreecho");
    return 0;
}
