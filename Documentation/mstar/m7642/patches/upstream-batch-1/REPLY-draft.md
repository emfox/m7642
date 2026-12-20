Hi Daniel,

On the IP question: they are not the same block nor a variant of it -- I do
not think a driver could be made to match with small changes -- but they are
clearly the same series, and a lot of the behaviour carries over, so your
drivers are a very useful reference for the M7642 side.  I would be glad to
help with the cleanup and maintenance of that pile of commits, but I have no
hardware to actually verify anything on, so for now I am of limited use
there.

On ethernet: I had a first look and did not find anything flushing the DMA
path, so that may well be exactly what is missing.  I will dig into it
slowly.  Thanks for the pointer.

Best regards,
Emfox
