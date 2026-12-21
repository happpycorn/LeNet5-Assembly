# Group 39 Final Presentation Script

**Target time:** About 2 minutes and 30 seconds for my two turns, including the live demo. My teammate’s section has its own timing.

**Estimated time:** 2 minutes 35 seconds to 2 minutes 45 seconds at 130 words per minute, allowing 10 to 20 extra seconds for demo steps that interrupt speaking.

## Opening and live demo · about 56–66 seconds

Hi everyone. We're Group 39. For our final project, we built a handwritten digit recognizer. We trained a LeNet-5 model in PyTorch and built an assembly program to run it. Let me show you how it works.

*[Open `Demo/sample-photos`.]*

Here are some photos of handwritten digits.

*[Choose a photo, such as `digit-7-light.png`, and copy it into the empty `Demo/input` folder.]*

Let's pick this one and copy it into the input folder.

*[Run `1-Preprocess.cmd`.]*

Next, I'll run the preprocessing script. It turns the image into a binary file that our program can read.

*[When `digit.bin` is ready, close the window and launch `2-Recognize.exe`.]*

Now, let's run our assembly program.

*[Point to the result and say the predicted digit shown on screen.]*

As you can see, the model predicts seven. It also shows the probability for each digit from zero to nine.

## After my teammate · comparison · about 67 seconds

So, how well does our program work?
To answer this, we looked at two things.
Does it give us the right results? And how fast is it?

*[Point to the left chart.]*

First, let's look at correctness.
We compared the output of each layer with PyTorch using ten test images.

Our maximum error was about four times ten to the minus six.

*[Point to the green and purple lines, then the orange line.]*

As you can see, our error is on the same order of magnitude as other implementations.
It's also below the tolerance shown by the orange line.

*[Point to the blue bars in the right chart.]*

Next, let's look at performance.

The blue bars show our assembly code.

Our code is faster than C without compiler optimizations.

But in practice, we usually turn these optimizations on.

*[Point to C3.]*

For example, in C3, we repeat the same calculations many times.

Modern compilers are very good at optimizing these loops.

So in this case, our assembly code still can't beat optimized C.

## Team contributions and AI use · about 32 seconds

*[Switch to the team contributions slide.]*

Finally, let's talk about how we divided the work.

We each did half of the project.

My teammate trained the model and exported the weights.

I worked on the assembly code, the demo, and the performance tests.

We also used AI to help us write code, fix bugs, and prepare our slides.

We tested the code ourselves to check both correctness and performance.

That's all for our presentation. Thank you!
