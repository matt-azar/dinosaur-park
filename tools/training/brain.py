"""The pack's network for learning. `src/training/brain.zig` runs the same
`act` layers in the simulation. Change both together."""
import numpy as np
import torch
from torch import nn


def layers(inputs, hidden, outputs, last):
    net = nn.Sequential(nn.Linear(inputs, hidden), nn.ReLU(), nn.Linear(hidden, hidden), nn.ReLU(), nn.Linear(hidden, outputs))
    for layer in net[::2]:
        nn.init.orthogonal_(layer.weight, 2 ** 0.5)
        nn.init.zeros_(layer.bias)
    nn.init.orthogonal_(net[-1].weight, last)
    return net


class Brain(nn.Module):
    def __init__(self, senses, directions, paces, hidden):
        super().__init__()
        self.sizes = senses, directions, paces, hidden
        self.act = layers(senses, hidden, directions + paces, 0.01)
        # Guesses how well the hunt will go. Only learning needs it.
        self.expect = layers(senses, hidden, 1, 1.0)

    def judge(self, seen, orders):
        """How likely these orders were, how open the choice is, and the expected reward."""
        direction, pace = self.act(seen).split(self.sizes[1:3], -1)
        choices = torch.distributions.Categorical(logits=direction), torch.distributions.Categorical(logits=pace)
        likely = sum(c.log_prob(orders[:, i]) for i, c in enumerate(choices))
        return likely, sum(c.entropy() for c in choices), self.expect(seen).squeeze(-1)

    def weights(self):
        """The `act` layers as src/training/brain.zig reads them."""
        with torch.no_grad():
            return np.concatenate([p.detach().cpu().numpy().ravel() for p in self.act.parameters()]).astype(np.float32)
